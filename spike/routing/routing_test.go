package main

import (
	"io"
	"math"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"gopkg.in/dnaeon/go-vcr.v4/pkg/cassette"
)

func near(a, b, tol float64) bool { return math.Abs(a-b) <= tol }

// Google の文書にある例。5 桁で読むと (38.5, -120.2) から始まる。
const googleExample = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"

func TestDecodePolyline(t *testing.T) {
	got, err := decodePolyline(googleExample, 5)
	if err != nil {
		t.Fatal(err)
	}
	want := []LonLat{{-120.2, 38.5}, {-120.95, 40.7}, {-126.453, 43.252}}
	if len(got) != len(want) {
		t.Fatalf("点の数 = %d、期待 %d", len(got), len(want))
	}
	for i := range want {
		if !near(got[i][0], want[i][0], 1e-9) || !near(got[i][1], want[i][1], 1e-9) {
			t.Errorf("点 %d = %v、期待 %v", i, got[i], want[i])
		}
	}
}

// 桁を取り違えると、座標がちょうど 10 倍ずれる。
func TestDecodePolylinePrecisionMatters(t *testing.T) {
	got, err := decodePolyline(googleExample, 6)
	if err != nil {
		t.Fatal(err)
	}
	if !near(got[0][1], 3.85, 1e-9) || !near(got[0][0], -12.02, 1e-9) {
		t.Errorf("6 桁で読んだ先頭 = %v、期待 [-12.02 3.85]", got[0])
	}
}

func TestDecodePolylineTruncated(t *testing.T) {
	if _, err := decodePolyline("_p~iF~ps", 5); err == nil {
		t.Error("途中で切れた polyline を読めてしまった")
	}
}

func TestHaversine(t *testing.T) {
	// 赤道上の経度 1 度は、約 111.195 km。
	if d := haversineM(LonLat{0, 0}, LonLat{1, 0}); !near(d, 111195, 5) {
		t.Errorf("経度 1 度 = %.0f m", d)
	}
}

// Valhalla の応答の形。フェリーの maneuver の長さ(km)だけを足す。
func TestParseValhalla(t *testing.T) {
	raw := `{"trip":{"legs":[{"shape":"` + googleExample + `","maneuvers":[
		{"length":1.5},{"length":6.329,"ferry":true},{"length":0.252,"ferry":true},{"length":2.0}]}],
		"summary":{"length":10.081}}}`
	r, err := parseValhalla([]byte(raw))
	if err != nil {
		t.Fatal(err)
	}
	if !near(r.DistanceM, 10081, 1e-6) || !near(r.FerryM, 6581, 1e-6) || len(r.Path) != 3 {
		t.Errorf("道のり %.0f、フェリー %.0f、点 %d", r.DistanceM, r.FerryM, len(r.Path))
	}
	// 6 桁で読んでいること。
	if !near(r.Path[0][1], 3.85, 1e-9) {
		t.Errorf("先頭の緯度 = %v", r.Path[0][1])
	}
}

// 以下 2 つの応答は、各 API の文書をもとに手で書いたもの。実際の応答では確かめていない。
func TestParseORS(t *testing.T) {
	raw := `{"type":"FeatureCollection","features":[{"geometry":{"type":"LineString",
		"coordinates":[[23.5,58.57],[23.4,58.58,12.0],[23.2,58.6]]},
		"properties":{"summary":{"distance":18500.5,"duration":13000},
		"extras":{"waytypes":{"summary":[{"value":2,"distance":11900.5,"amount":64.3},{"value":9,"distance":6600,"amount":35.7}]}}}}]}`
	r, err := parseORS([]byte(raw))
	if err != nil {
		t.Fatal(err)
	}
	if !near(r.DistanceM, 18500.5, 1e-6) || !near(r.FerryM, 6600, 1e-6) || len(r.Path) != 3 {
		t.Errorf("道のり %.1f、フェリー %.0f、点 %d", r.DistanceM, r.FerryM, len(r.Path))
	}
	if r.Path[1] != (LonLat{23.4, 58.58}) {
		t.Errorf("標高つきの点 = %v", r.Path[1])
	}
}

func TestParseORSError(t *testing.T) {
	err := parseORSError(404, []byte(`{"error":{"code":2010,"message":"Could not find routable point within a radius of 350.0 meters"}}`))
	if !strings.HasPrefix(err.Error(), "2010: Could not find") {
		t.Errorf("経路の失敗 = %v", err)
	}
	err = parseORSError(403, []byte(`{"error":"Access to this API has been disallowed"}`))
	if err.Error() != "403: Access to this API has been disallowed" {
		t.Errorf("認証の失敗 = %v", err)
	}
}

func TestParseGeoapify(t *testing.T) {
	raw := `{"features":[{"geometry":{"type":"MultiLineString","coordinates":[[[134.05,34.353],[134.1,34.4],[134.17,34.478]]]},
		"properties":{"distance":19000,"ferry":true,"legs":[{"steps":[
		{"distance":500},{"distance":18000,"ferry":true},{"distance":500}]}]}}]}`
	r, err := parseGeoapify([]byte(raw))
	if err != nil {
		t.Fatal(err)
	}
	if !near(r.DistanceM, 19000, 1e-6) || !near(r.FerryM, 18000, 1e-6) || len(r.Path) != 3 {
		t.Errorf("道のり %.0f、フェリー %.0f、点 %d", r.DistanceM, r.FerryM, len(r.Path))
	}
}

func TestSummarize(t *testing.T) {
	p := Pair{From: Point{Lon: 0, Lat: 0}, To: Point{Lon: 0.2, Lat: 0}}
	// 始点から 0.01 度ずれた道に乗り、少し遠回りして着く。
	route := Route{
		Path:      []LonLat{{0, 0.01}, {0.1, 0.05}, {0.2, 0}},
		DistanceM: pathLengthM([]LonLat{{0, 0.01}, {0.1, 0.05}, {0.2, 0}}),
		FerryM:    1234.4,
	}
	o := summarize("x", p, route, nil)
	if !o.OK || len(o.Warnings) != 0 {
		t.Fatalf("OK = %v、warnings = %v", o.OK, o.Warnings)
	}
	if !near(o.SnapFromM, 1112, 1) || o.SnapToM != 0 || o.FerryM != 1234 {
		t.Errorf("snap %.0f/%.0f、フェリー %.0f", o.SnapFromM, o.SnapToM, o.FerryM)
	}
	if o.Circuity <= 1 || o.Circuity > 1.2 {
		t.Errorf("circuity = %v", o.Circuity)
	}
}

// 6 桁の polyline を 5 桁で読んだような、10 倍ずれた折れ線には印が付く。
func TestSummarizeWarnsOnBrokenPath(t *testing.T) {
	p := Pair{From: Point{Lon: 1, Lat: 1}, To: Point{Lon: 1.2, Lat: 1}}
	route := Route{Path: []LonLat{{10, 10}, {11, 10.5}, {12, 10}}, DistanceM: 23000}
	o := summarize("x", p, route, nil)
	if len(o.Warnings) != 2 {
		t.Errorf("warnings = %v", o.Warnings)
	}
}

func TestSummarizeError(t *testing.T) {
	o := summarize("x", Pair{}, Route{}, &RouteError{Code: "442", Message: "No path could be found for input"})
	if o.OK || o.ErrorCode != "442" || o.Error == "" {
		t.Errorf("結果 = %+v", o)
	}
}

func TestStripKey(t *testing.T) {
	got := stripKey("https://api.geoapify.com/v1/routing?mode=walk&apiKey=secret123")
	if strings.Contains(got, "secret123") || !strings.Contains(got, "apiKey=REDACTED") {
		t.Errorf("キーが残っている: %s", got)
	}
}

// 録る前に、キーが header からも URL からも消えること。キーが原因の失敗は録らないこと。
func TestScrubAndFilter(t *testing.T) {
	newInteraction := func(code int) *cassette.Interaction {
		return &cassette.Interaction{
			Request: cassette.Request{
				URL:     "https://example.com/route?apiKey=secret123&mode=walk",
				Headers: http.Header{"Authorization": {"secret456"}},
				Form:    url.Values{"apiKey": {"secret123"}},
			},
			Response: cassette.Response{Code: code},
		}
	}
	i := newInteraction(404)
	if err := scrubAndFilter(i); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(i.Request.URL, "secret") || i.Request.Headers.Get("Authorization") != "" || i.Request.Form.Has("apiKey") {
		t.Errorf("キーが残っている: %+v", i.Request)
	}
	if i.DiscardOnSave {
		t.Error("経路が引けないという答え(404)は録る")
	}
	for _, code := range []int{401, 403, 429, 503} {
		i := newInteraction(code)
		_ = scrubAndFilter(i)
		if !i.DiscardOnSave {
			t.Errorf("%d を録ってしまう", code)
		}
	}
}

func TestMatchIgnoringKey(t *testing.T) {
	recorded := cassette.Request{Method: "POST", URL: "https://example.com/r?apiKey=REDACTED", Body: `{"a":1}`}
	req, _ := http.NewRequest("POST", "https://example.com/r?apiKey=live", strings.NewReader(`{"a":1}`))
	if !matchIgnoringKey(req, recorded) {
		t.Error("キーだけが違うリクエストが一致しない")
	}
	other, _ := http.NewRequest("POST", "https://example.com/r?apiKey=live", strings.NewReader(`{"a":2}`))
	if matchIgnoringKey(other, recorded) {
		t.Error("本文が違うリクエストが一致してしまう")
	}
}

// 録って再生するところを、手元のサーバーを相手に通しで確かめる。
// cassette のファイルにキーが残らないこと、再生のときは通信しないこと。
func TestCassetteRecordAndReplay(t *testing.T) {
	hits, gotUA := 0, ""
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits++
		gotUA = r.Header.Get("User-Agent")
		_, _ = io.WriteString(w, `{"ok":true}`)
	}))
	defer srv.Close()
	t.Chdir(t.TempDir())

	call := func(client *http.Client, key string) (string, bool) {
		t.Helper()
		req, _ := http.NewRequest(http.MethodPost, srv.URL+"/route?mode=walk&apiKey="+key, strings.NewReader(`{"a":1}`))
		req.Header.Set("Authorization", "header-"+key)
		resp, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		body, _ := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		_, replayed := elapsedOf(resp, time.Millisecond)
		return string(body), replayed
	}

	// 1 回目: キーがあるので、実際に送って録る。
	client, stop, err := newCassetteClient("test", true)
	if err != nil {
		t.Fatal(err)
	}
	if body, replayed := call(client, "secret123"); body != `{"ok":true}` || replayed {
		t.Fatalf("録るとき: body = %q、replayed = %v", body, replayed)
	}
	if err := stop(); err != nil {
		t.Fatal(err)
	}
	if gotUA != "spawnwalk-routing-spike" {
		t.Errorf("User-Agent = %q", gotUA)
	}
	saved, err := os.ReadFile("cassettes/test.yaml")
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(saved), "secret123") {
		t.Errorf("cassette にキーが残っている")
	}

	// 2 回目: キーがなくても、録ったものを再生する。サーバーには届かない。
	client, stop, err = newCassetteClient("test", false)
	if err != nil {
		t.Fatal(err)
	}
	if body, replayed := call(client, ""); body != `{"ok":true}` || !replayed {
		t.Errorf("再生のとき: body = %q、replayed = %v", body, replayed)
	}
	if err := stop(); err != nil {
		t.Fatal(err)
	}
	if hits != 1 {
		t.Errorf("サーバーに届いた回数 = %d、期待 1", hits)
	}

	// cassette がなく、キーもないときは、使えないと返す。
	if _, _, err := newCassetteClient("none", false); err != errNoCassette {
		t.Errorf("err = %v", err)
	}
}
