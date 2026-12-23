package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"time"
)

// geoapify は Geoapify の Routing API。
type geoapify struct {
	key    string
	client *http.Client
	reason string
}

func newGeoapify(key string) (*geoapify, func() error) {
	g := &geoapify{key: key}
	client, stop, err := newCassetteClient("geoapify", key != "")
	if err != nil {
		g.reason = err.Error() + "。.env に GEOAPIFY_API_KEY を入れて make run を実行する"
		return g, func() error { return nil }
	}
	g.client = client
	return g, stop
}

func (g *geoapify) Info() BackendInfo {
	return BackendInfo{
		ID:          "geoapify",
		Label:       "Geoapify(外部)",
		Kind:        "external",
		Costing:     "mode: walk、type: short(距離で最適化)",
		Snapping:    "既定のまま(文書に、動かす距離の上限の記載は見つからなかった)",
		Terms:       "製品ページが「結果は保存・再配布できる」と書いている(規約の本文には記載なし)。無料プランは 1 日 3,000 credit で、経路 1 本が 1 credit。商用は料金ページでは可、規約では「制限つき・要問い合わせ」",
		Attribution: "Powered by Geoapify | © OpenStreetMap contributors",
		Available:   g.client != nil,
		Unavailable: g.reason,
	}
}

type geoapifyResponse struct {
	Features []struct {
		Geometry struct {
			Type        string          `json:"type"`
			Coordinates json.RawMessage `json:"coordinates"`
		} `json:"geometry"`
		Properties struct {
			Distance float64 `json:"distance"`
			Ferry    bool    `json:"ferry"`
			Legs     []struct {
				Steps []struct {
					Distance float64 `json:"distance"`
					Ferry    bool    `json:"ferry"`
				} `json:"steps"`
			} `json:"legs"`
		} `json:"properties"`
	} `json:"features"`
}

func (g *geoapify) Route(ctx context.Context, from, to Point) (Route, error) {
	q := url.Values{}
	// Geoapify の waypoints だけは、緯度、経度の順。
	q.Set("waypoints", fmt.Sprintf("%s,%s|%s,%s",
		fmtCoord(from.Lat), fmtCoord(from.Lon), fmtCoord(to.Lat), fmtCoord(to.Lon)))
	q.Set("mode", "walk")
	q.Set("type", "short")
	q.Set("details", "route_details")
	q.Set("apiKey", g.key)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://api.geoapify.com/v1/routing?"+q.Encode(), nil)
	if err != nil {
		return Route{}, err
	}

	start := time.Now()
	resp, err := g.client.Do(req)
	if err != nil {
		return Route{}, err
	}
	raw, err := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if err != nil {
		return Route{}, err
	}
	elapsed, replayed := elapsedOf(resp, time.Since(start))

	if resp.StatusCode != http.StatusOK {
		var e struct {
			Error   string `json:"error"`
			Message string `json:"message"`
		}
		msg := string(raw)
		if json.Unmarshal(raw, &e) == nil && (e.Message != "" || e.Error != "") {
			msg = e.Message
			if msg == "" {
				msg = e.Error
			}
		}
		return Route{Elapsed: elapsed, Replayed: replayed}, &RouteError{Code: strconv.Itoa(resp.StatusCode), Message: msg}
	}
	route, err := parseGeoapify(raw)
	route.Elapsed, route.Replayed = elapsed, replayed
	return route, err
}

// parseGeoapify は Geoapify の GeoJSON の応答を Route に直す。
// 経路は MultiLineString(waypoint のあいだごとに 1 本)で返るので、つなげて 1 本にする。
func parseGeoapify(raw []byte) (Route, error) {
	var res geoapifyResponse
	if err := json.Unmarshal(raw, &res); err != nil {
		return Route{}, fmt.Errorf("geoapify: 応答が読めない: %w", err)
	}
	if len(res.Features) == 0 {
		return Route{}, fmt.Errorf("geoapify: 応答に経路がない")
	}
	f := res.Features[0]
	var lines [][][]float64
	switch f.Geometry.Type {
	case "MultiLineString":
		if err := json.Unmarshal(f.Geometry.Coordinates, &lines); err != nil {
			return Route{}, fmt.Errorf("geoapify: 座標が読めない: %w", err)
		}
	case "LineString":
		var line [][]float64
		if err := json.Unmarshal(f.Geometry.Coordinates, &line); err != nil {
			return Route{}, fmt.Errorf("geoapify: 座標が読めない: %w", err)
		}
		lines = [][][]float64{line}
	default:
		return Route{}, fmt.Errorf("geoapify:  geometry が想定外: %q", f.Geometry.Type)
	}
	route := Route{DistanceM: f.Properties.Distance}
	for _, line := range lines {
		for _, c := range line {
			if len(c) < 2 {
				return Route{}, fmt.Errorf("geoapify: 座標が 2 つ未満")
			}
			route.Path = append(route.Path, LonLat{c[0], c[1]})
		}
	}
	for _, leg := range f.Properties.Legs {
		for _, s := range leg.Steps {
			if s.Ferry {
				route.FerryM += s.Distance
			}
		}
	}
	return route, nil
}

func fmtCoord(v float64) string {
	return strconv.FormatFloat(v, 'f', -1, 64)
}
