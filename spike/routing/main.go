// routing は、経路探索の候補を同じ OD pair で比べる spike。捨てコード。
//
// pairs.json の組を、手元の Valhalla と外部 API に流し、結果を API の leg の形
// (path と distance_m)に揃えて results/results.json に書く。web/index.html がそれを読む。
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"math"
	"os"
	"time"
)

// Pair は、比べる始点と終点の組(OD pair)。
type Pair struct {
	ID       string `json:"id"`
	Category string `json:"category"`
	Label    string `json:"label"`
	Note     string `json:"note"`
	From     Point  `json:"from"`
	To       Point  `json:"to"`
}

// Outcome は、1 つの組に対する 1 つの backend の結果。
type Outcome struct {
	Backend string `json:"backend"`
	OK      bool   `json:"ok"`
	// ErrorCode と Error は、引けなかったときの理由。
	ErrorCode string `json:"error_code,omitempty"`
	Error     string `json:"error,omitempty"`
	// DistanceM は backend が答えた道のり。
	DistanceM float64 `json:"distance_m,omitempty"`
	// PathLengthM は、返ってきた折れ線を測り直した長さ。DistanceM と大きくずれたら、変換の誤りを疑う。
	PathLengthM float64 `json:"path_length_m,omitempty"`
	// Circuity は、道のりを直線距離で割った比。
	Circuity float64 `json:"circuity,omitempty"`
	// SnapFromM・SnapToM は、渡した点から、折れ線の端までの距離。
	SnapFromM float64 `json:"snap_from_m"`
	SnapToM   float64 `json:"snap_to_m"`
	// FerryM は、フェリーに乗っている区間の長さ。
	FerryM float64 `json:"ferry_m"`
	// ElapsedMs は応答時間。Valhalla は 3 回の中央値、外部 API は録ったときの 1 回。
	ElapsedMs float64 `json:"elapsed_ms"`
	Replayed  bool    `json:"replayed"`
	Points    int     `json:"points"`
	// Warnings は、結果を疑うべき印。
	Warnings []string `json:"warnings,omitempty"`
	Path     []LonLat `json:"path,omitempty"`
}

// PairResult は、1 つの組と、その全 backend の結果。
type PairResult struct {
	Pair
	// StraightM は始点と終点の直線距離。
	StraightM float64   `json:"straight_m"`
	Outcomes  []Outcome `json:"outcomes"`
}

// Results は results.json の全体。
type Results struct {
	GeneratedAt string          `json:"generated_at"`
	Backends    []BackendInfo   `json:"backends"`
	Pairs       []PairResult    `json:"pairs"`
	Tiles       json.RawMessage `json:"tiles,omitempty"`
	Candidates  json.RawMessage `json:"candidates,omitempty"`
}

// leg の幅(直線距離)。PROGRESS の段 4 がまだ決めていないので、モックの値を使う。
const (
	minStraightM = 15_000
	maxStraightM = 38_000
)

func main() {
	valhallaURL := flag.String("valhalla", "http://localhost:8002", "手元の Valhalla の URL")
	pairsPath := flag.String("pairs", "pairs.json", "OD pair の一覧")
	outPath := flag.String("out", "results/results.json", "結果の書き出し先")
	flag.Parse()

	if err := run(*valhallaURL, *pairsPath, *outPath); err != nil {
		log.Fatal(err)
	}
}

func run(valhallaURL, pairsPath, outPath string) (err error) {
	var pairs []Pair
	if err := readJSON(pairsPath, &pairs); err != nil {
		return err
	}
	for _, p := range pairs {
		d := haversineM(lonLat(p.From), lonLat(p.To))
		if d < minStraightM || d > maxStraightM {
			return fmt.Errorf("%s: 直線距離 %.1f km が leg の幅(15〜38 km)の外", p.ID, d/1000)
		}
	}

	orsBackend, stopORS := newORS(os.Getenv("ORS_API_KEY"))
	geoapifyBackend, stopGeoapify := newGeoapify(os.Getenv("GEOAPIFY_API_KEY"))
	// cassette は stop で書かれる。途中で失敗しても、録れたぶんは残す。
	defer func() { err = errors.Join(err, stopORS(), stopGeoapify()) }()

	backends := []Backend{newValhalla(valhallaURL), orsBackend, geoapifyBackend}

	results := Results{GeneratedAt: time.Now().UTC().Format(time.RFC3339)}
	infos := make([]BackendInfo, len(backends))
	for i, b := range backends {
		infos[i] = b.Info()
		if !infos[i].Available {
			log.Printf("%s は使えない: %s", infos[i].ID, infos[i].Unavailable)
		}
	}
	results.Backends = infos

	ctx := context.Background()
	for _, p := range pairs {
		pr := PairResult{Pair: p, StraightM: round(haversineM(lonLat(p.From), lonLat(p.To)), 0)}
		for i, b := range backends {
			if !infos[i].Available {
				continue
			}
			route, routeErr := b.Route(ctx, p.From, p.To)
			o := summarize(infos[i].ID, p, route, routeErr)
			pr.Outcomes = append(pr.Outcomes, o)
			if o.OK {
				log.Printf("%-16s %-18s %6.1f km  circuity %.2f  snap %5.0f/%5.0f m  ferry %5.1f km  %6.0f ms",
					p.ID, o.Backend, o.DistanceM/1000, o.Circuity, o.SnapFromM, o.SnapToM, o.FerryM/1000, o.ElapsedMs)
			} else {
				log.Printf("%-16s %-18s 失敗 [%s] %s", p.ID, o.Backend, o.ErrorCode, o.Error)
			}
		}
		results.Pairs = append(results.Pairs, pr)
	}

	// あれば、tiles を作った記録と、候補から外したものの一覧を一緒に載せる。
	results.Tiles = readRaw("results/tiles.json")
	results.Candidates = readRaw("candidates.json")

	out, err := json.Marshal(results)
	if err != nil {
		return err
	}
	return os.WriteFile(outPath, out, 0o644)
}

// summarize は、backend の答えから、比べるための数値を出す。
func summarize(backend string, p Pair, route Route, routeErr error) Outcome {
	o := Outcome{
		Backend:   backend,
		ElapsedMs: round(float64(route.Elapsed)/float64(time.Millisecond), 1),
		Replayed:  route.Replayed,
	}
	if routeErr != nil {
		var re *RouteError
		if errors.As(routeErr, &re) {
			o.ErrorCode, o.Error = re.Code, re.Message
		} else {
			o.ErrorCode, o.Error = "client", routeErr.Error()
		}
		return o
	}
	if len(route.Path) < 2 {
		o.ErrorCode, o.Error = "client", "折れ線の点が 2 つ未満"
		return o
	}

	straight := haversineM(lonLat(p.From), lonLat(p.To))
	o.OK = true
	o.DistanceM = round(route.DistanceM, 0)
	o.PathLengthM = round(pathLengthM(route.Path), 0)
	o.Circuity = round(route.DistanceM/straight, 3)
	o.SnapFromM = round(haversineM(lonLat(p.From), route.Path[0]), 0)
	o.SnapToM = round(haversineM(lonLat(p.To), route.Path[len(route.Path)-1]), 0)
	o.FerryM = round(route.FerryM, 0)
	o.Points = len(route.Path)

	// 折れ線を測り直した長さが、答えの道のりと 5% 以上ずれたら、桁や順序の取り違えを疑う。
	if route.DistanceM > 0 && math.Abs(o.PathLengthM-route.DistanceM)/route.DistanceM > 0.05 {
		o.Warnings = append(o.Warnings, fmt.Sprintf("折れ線の長さ(%.1f km)と道のり(%.1f km)が 5%% 以上ずれている", o.PathLengthM/1000, route.DistanceM/1000))
	}
	// 端が渡した点から直線距離より遠いなら、座標の読み違いを疑う。
	if o.SnapFromM > straight || o.SnapToM > straight {
		o.Warnings = append(o.Warnings, "折れ線の端が、渡した点から直線距離より遠い")
	}

	o.Path = make([]LonLat, len(route.Path))
	for i, c := range route.Path {
		o.Path[i] = LonLat{round(c[0], 6), round(c[1], 6)}
	}
	return o
}

func lonLat(p Point) LonLat { return LonLat{p.Lon, p.Lat} }

func round(v float64, digits int) float64 {
	f := math.Pow10(digits)
	return math.Round(v*f) / f
}

func readJSON(path string, v any) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if err := json.Unmarshal(raw, v); err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	return nil
}

// readRaw は JSON のファイルをそのまま返す。なければ nil。
func readRaw(path string) json.RawMessage {
	raw, err := os.ReadFile(path)
	if err != nil || !json.Valid(raw) {
		return nil
	}
	return raw
}
