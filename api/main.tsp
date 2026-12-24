import "@typespec/http";
import "@typespec/openapi";

using Http;
using OpenAPI;

/**
 * spawnwalk のサーバーとアプリの間の入出力。MVP の 3 本と死活確認を載せる。
 * `POST /pois` は、沿道の場所を作る段で足す。
 *
 * 全体に通じる決まり:
 *
 * - 座標は WGS84 の度。どこでも経度、緯度の順に書く。1 点は `{"lon": ..., "lat": ...}`、折れ線は `[経度, 緯度]` の列で表す(GeoJSON と同じ順)
 * - 距離は m の整数、方角は北を 0 として時計回りの度
 * - 名所と街の名前は、日本語と英語の両方を返す(`{"ja": ..., "en": ...}`)。どちらを出すかは、アプリが端末の言語で決める。API は言語を受け取らない
 * - 街の名前(`town`)は、その点を含む街か、街の外なら自治体の名前。読める名前がない欄には、上の区域(郡、州・県)の名前が入る。欄ごとに上げるので、`ja` と `en` が別の区域を指すことがある
 * - 国は ISO 3166-1 alpha-2、地域は ISO 3166-2 のコードで返す。国の名前と国旗は、アプリがコードから出す
 * - あとからフィールドが増えることがあるので、知らないフィールドは無視する
 * - サーバーは状態を持たない。同じリクエストには同じ答えを返す(外部サービスのデータが変わった場合を除く)
 * - 認証はない(アカウントは要らない)。濫用への備えは、デプロイの段で決める
 * - エラーの 4xx は「同じリクエストを送り直しても通らない」、5xx は「同じリクエストで、あとからやり直せる」
 * - 例は `examples/` の JSON にある。サーバーとアプリの両方のテストが、同じファイルを読む
 */
@service(#{ title: "spawnwalk API" })
@info(#{ version: "0.1.0" })
@server("http://localhost:8080", "手元(server で make run)")
namespace Spawnwalk;

// ---------- エンドポイント ----------

/** 死活確認。 */
@route("/healthz")
@get
op healthz(): {
  status: "ok";
};

/**
 * スポーン地点を返す。Street View の屋外の画像がある地点から、seed に応じて 1 か所を選ぶ。
 * 最初の 1 回だけ呼ぶ。同じ seed には同じ地点を返す。
 */
@route("/spawn")
@post
op spawn(@body body: SpawnRequest):
  | SpawnResponse
  | InvalidRequest
  | SpawnNotFound
  | Internal
  | UpstreamUnavailable;

/**
 * 次の宿場の候補を、経路つきで返す。これまでの道へ戻る方角のものは入らない。
 *
 * 候補の並びは seed と始点で決まり、呼び直しても変わらない。
 * 最初の leg は選ばせないので、アプリは `candidates` の先頭を使う。
 */
@route("/legs")
@post
op legs(@body body: LegsRequest):
  | LegsResponse
  | InvalidRequest
  | NoCandidates
  | Internal
  | UpstreamUnavailable;

/**
 * 現地の座標から、国と地域のコードを返す。
 * どの地域の形にも入らない点(海の上など)には、最寄りの地域を返す。範囲内の座標なら、必ず 200 になる。
 */
@route("/region")
@get
op region(@query lon: Longitude, @query lat: Latitude):
  | Region
  | InvalidRequest
  | Internal;

// ---------- /spawn ----------

model SpawnRequest {
  seed: Seed;
}

model SpawnResponse {
  /** Street View の画像がある地点そのもの(候補点から最寄りの画像へ寄せたあと)。 */
  location: Point;

  /**
   * 地点を含む街の名前。街の外なら、自治体の名前。
   * 読める名前がない欄には、上の区域(郡、州・県)の名前が入る。州・県まで上げてもなければ null。
   */
  town: LocalizedName | null;

  /** 地点を含む国。`town` と同じデータから求めるので、街と国は食い違わない。 */
  country_code: CountryCode;
}

// ---------- /legs ----------

model LegsRequest {
  seed: Seed;

  /** 始点。スポーン地点か、いま着いた宿場の `location`。 */
  from: Point;

  /**
   * これまでの道のあらまし。スポーン地点と、通った宿場の `location` を、通った順に並べる。
   * `from` は入れない。最初の leg では空の配列になる。
   */
  @maxItems(2000)
  trail: Point[];
}

model LegsResponse {
  @minItems(1)
  @maxItems(3)
  candidates: Leg[];
}

/**
 * 宿場から次の宿場までの 1 区間。
 * 始点の名前や街は入れない(前の leg の `to` か、スポーン地点として、アプリが持っている)。
 */
model Leg {
  to: Waypoint;

  /**
   * 経路探索が測った道のり(m)。`path` の頂点の間を足した長さとは少しずれることがある。
   * アプリはこの値を正とし、`path` の上の位置は比で求める。
   */
  @minValue(1)
  distance_m: int32;

  /** 始点から見た宿場の方角(経路の向きではなく、2 点を結んだ向き)。北が 0、東が 90。 */
  @minValue(0)
  @maxValueExclusive(360)
  bearing_deg: float64;

  /**
   * 経路の折れ線。`[経度, 緯度]` の列で、間引いていない。
   * 最初の点はリクエストの `from`、最後の点は `to.location` と一致する(道路の上の点との間は、直線でつないである)。
   * そのため、leg をつないだ線は途切れない。
   */
  @minItems(2)
  path: [Longitude, Latitude][];
}

/** 宿場。leg の終点になる名所。 */
model Waypoint {
  /** 名所の名前。 */
  name: LocalizedName;

  /** 名所がある街の名前。決まりは `SpawnResponse` の `town` と同じ。 */
  town: LocalizedName | null;

  country_code: CountryCode;

  /** 名所そのものの座標。次の `/legs` の `from` に、そのまま使う。 */
  location: Point;
}

// ---------- /region ----------

model Region {
  country_code: CountryCode;

  /** ISO 3166-2(例: `SE-O`)。コードが決まっていない地域では null。 */
  region_code: string | null;

  /** 地域の名前(Natural Earth の表記)。 */
  region_name: string | null;
}

// ---------- 共通の型 ----------

/**
 * 日本語と英語の名前。どちらも必ず入っているので、アプリは選んだ方をそのまま出せる。
 * その言葉の名前がデータにないときは、サーバーが別の言葉の名前で埋める。
 *
 * 名所の名前は、埋める先がなければ現地の言葉の名前のままになる(ラテン文字でない文字のこともある)。
 * 街の名前(`town`)は、そうなる前に上の区域の名前へ上げるので、`en` は英語かラテン文字、`ja` は日本語か英語かラテン文字になる。
 */
model LocalizedName {
  /** 日本語の名前。なければ英語の名前、それもなければ現地の言葉の名前が入る。 */
  @minLength(1)
  ja: string;

  /** 英語の名前。なければ現地の言葉の名前が入る。 */
  @minLength(1)
  en: string;
}

/** 現地(旅先)の 1 点。 */
model Point {
  lon: Longitude;
  lat: Latitude;
}

/** 緯度(度)。 */
@minValue(-90)
@maxValue(90)
scalar Latitude extends float64;

/** 経度(度)。 */
@minValue(-180)
@maxValue(180)
scalar Longitude extends float64;

/** 端末が最初に 1 度だけ作って持ち続ける乱数の種。`/spawn` にも `/legs` にも同じ値を送る。 */
scalar Seed extends uint32;

/** ISO 3166-1 alpha-2(例: `SE`)。 */
@pattern("^[A-Z]{2}$")
scalar CountryCode extends string;

// ---------- エラー ----------

/** エラーの応答。どのエンドポイントも、この形で返す。 */
@error
model Failure<Status, Code extends string> {
  @statusCode status: Status;

  /** アプリが分岐に使うコード。 */
  error: Code;

  /** 人が読むための説明(英語)。ログと開発のためのもので、画面には出さない。 */
  message: string;
}

/** JSON として読めない、必須のフィールドがない、値が範囲の外にある。 */
model InvalidRequest is Failure<400, "invalid_request">;

/** この seed では、上限の回数まで引いても地点が決まらなかった。別の seed で呼び直す。 */
model SpawnNotFound is Failure<422, "spawn_not_found">;

/**
 * この始点からは、候補が 1 件も出なかった(島、海岸、経路が引けない国境など)。
 * 呼び直しても変わらない。
 */
model NoCandidates is Failure<422, "no_candidates">;

/** サーバーの中の失敗。 */
model Internal is Failure<500, "internal">;

/** まだ実装していないエンドポイントが返す。どのエンドポイントの応答にも載せていない。 */
model NotImplemented is Failure<501, "not_implemented">;

/**
 * 外部サービス(Street View metadata、Nominatim、Wikidata、Overpass、経路探索)が答えなかった。
 * 同じリクエストで、あとからやり直せる。
 */
model UpstreamUnavailable is Failure<503, "upstream_unavailable">;
