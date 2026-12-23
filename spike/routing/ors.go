package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"time"
)

// ors は openrouteservice(HeiGIT の公開 API)。
type ors struct {
	key    string
	client *http.Client
	reason string
}

// orsWaytypeFerry は、extra_info の waytypes でフェリーを表す値。
const orsWaytypeFerry = 9

func newORS(key string) (*ors, func() error) {
	o := &ors{key: key}
	client, stop, err := newCassetteClient("openrouteservice", key != "")
	if err != nil {
		o.reason = err.Error() + "。.env に ORS_API_KEY を入れて make run を実行する"
		return o, func() error { return nil }
	}
	o.client = client
	return o, stop
}

func (o *ors) Info() BackendInfo {
	return BackendInfo{
		ID:          "openrouteservice",
		Label:       "openrouteservice(外部)",
		Kind:        "external",
		Costing:     `profile: foot-walking、preference: "shortest"`,
		Snapping:    "既定のまま。350 m 以内に道がなければ失敗にする(radiuses で広げられる)",
		Terms:       "保存してよい(FAQ が、応答を保存して使い回すことを勧めている)。無料の Standard plan で商用も可。Directions は 1 日 2,000 回・毎分 40 回。結果のライセンスは CC BY-SA 4.0",
		Attribution: "© openrouteservice.org by HeiGIT | Map data © OpenStreetMap contributors",
		Available:   o.client != nil,
		Unavailable: o.reason,
	}
}

type orsResponse struct {
	Features []struct {
		Geometry struct {
			Coordinates [][]float64 `json:"coordinates"`
		} `json:"geometry"`
		Properties struct {
			Summary struct {
				Distance float64 `json:"distance"`
			} `json:"summary"`
			Extras struct {
				Waytypes struct {
					Summary []struct {
						Value    float64 `json:"value"`
						Distance float64 `json:"distance"`
					} `json:"summary"`
				} `json:"waytypes"`
			} `json:"extras"`
		} `json:"properties"`
	} `json:"features"`
}

func (o *ors) Route(ctx context.Context, from, to Point) (Route, error) {
	body, err := json.Marshal(map[string]any{
		"coordinates": [][2]float64{{from.Lon, from.Lat}, {to.Lon, to.Lat}},
		"preference":  "shortest",
		"extra_info":  []string{"waytypes"},
	})
	if err != nil {
		return Route{}, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost,
		"https://api.openrouteservice.org/v2/directions/foot-walking/geojson", bytes.NewReader(body))
	if err != nil {
		return Route{}, err
	}
	req.Header.Set("Authorization", o.key)
	req.Header.Set("Content-Type", "application/json")

	start := time.Now()
	resp, err := o.client.Do(req)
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
		return Route{Elapsed: elapsed, Replayed: replayed}, parseORSError(resp.StatusCode, raw)
	}
	route, err := parseORS(raw)
	route.Elapsed, route.Replayed = elapsed, replayed
	return route, err
}

// parseORS は openrouteservice の GeoJSON の応答を Route に直す。
func parseORS(raw []byte) (Route, error) {
	var res orsResponse
	if err := json.Unmarshal(raw, &res); err != nil {
		return Route{}, fmt.Errorf("openrouteservice: 応答が読めない: %w", err)
	}
	if len(res.Features) == 0 {
		return Route{}, fmt.Errorf("openrouteservice: 応答に経路がない")
	}
	f := res.Features[0]
	route := Route{DistanceM: f.Properties.Summary.Distance}
	for _, c := range f.Geometry.Coordinates {
		if len(c) < 2 {
			return Route{}, fmt.Errorf("openrouteservice: 座標が 2 つ未満")
		}
		// GeoJSON なので [経度, 緯度]。標高が付いていても捨てる。
		route.Path = append(route.Path, LonLat{c[0], c[1]})
	}
	for _, w := range f.Properties.Extras.Waytypes.Summary {
		if int(w.Value) == orsWaytypeFerry {
			route.FerryM += w.Distance
		}
	}
	return route, nil
}

// parseORSError は、失敗の応答から理由を取り出す。
// 経路の失敗は {"error": {"code": 2010, "message": "..."}}、認証の失敗は {"error": "..."} で返る。
func parseORSError(status int, raw []byte) error {
	var withCode struct {
		Error struct {
			Code    int    `json:"code"`
			Message string `json:"message"`
		} `json:"error"`
	}
	if json.Unmarshal(raw, &withCode) == nil && withCode.Error.Message != "" {
		return &RouteError{Code: strconv.Itoa(withCode.Error.Code), Message: withCode.Error.Message}
	}
	var plain struct {
		Error string `json:"error"`
	}
	if json.Unmarshal(raw, &plain) == nil && plain.Error != "" {
		return &RouteError{Code: strconv.Itoa(status), Message: plain.Error}
	}
	return &RouteError{Code: strconv.Itoa(status), Message: string(raw)}
}
