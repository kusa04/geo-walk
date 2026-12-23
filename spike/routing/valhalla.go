package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"sort"
	"strconv"
	"time"
)

// valhalla は、手元の Docker で動かす Valhalla。
type valhalla struct {
	baseURL string
	client  *http.Client
	// samples は応答時間を測る回数。中央値を取る。
	samples int
}

func newValhalla(baseURL string) *valhalla {
	return &valhalla{baseURL: baseURL, client: &http.Client{Timeout: 60 * time.Second}, samples: 3}
}

func (v *valhalla) Info() BackendInfo {
	info := BackendInfo{
		ID:          "valhalla",
		Label:       "Valhalla(自前)",
		Kind:        "self-hosted",
		Costing:     `costing: pedestrian、costing_options.pedestrian.shortest: true(距離だけ)`,
		Snapping:    "既定のまま。35 km 以内でいちばん近い道へ動かす(search_cutoff)。50 ノード以上つながった道を優先する(minimum_reachability)",
		Terms:       "ソフトウェアは MIT。データは OpenStreetMap(ODbL)で、保存に制限はない",
		Attribution: "© OpenStreetMap contributors",
		Available:   true,
	}
	resp, err := v.client.Get(v.baseURL + "/status")
	if err != nil {
		info.Available = false
		info.Unavailable = "Valhalla に繋がらない。make up で起動する(" + v.baseURL + ")"
		return info
	}
	_ = resp.Body.Close()
	return info
}

type valhallaRequest struct {
	Locations      []valhallaLocation `json:"locations"`
	Costing        string             `json:"costing"`
	CostingOptions map[string]any     `json:"costing_options"`
	Units          string             `json:"units"`
}

type valhallaLocation struct {
	Lon float64 `json:"lon"`
	Lat float64 `json:"lat"`
}

type valhallaResponse struct {
	Trip struct {
		Legs []struct {
			Shape     string `json:"shape"`
			Maneuvers []struct {
				Length float64 `json:"length"`
				Ferry  bool    `json:"ferry"`
			} `json:"maneuvers"`
		} `json:"legs"`
		Summary struct {
			Length float64 `json:"length"`
		} `json:"summary"`
	} `json:"trip"`
}

type valhallaError struct {
	ErrorCode int    `json:"error_code"`
	Error     string `json:"error"`
}

func (v *valhalla) Route(ctx context.Context, from, to Point) (Route, error) {
	body, err := json.Marshal(valhallaRequest{
		Locations:      []valhallaLocation{{from.Lon, from.Lat}, {to.Lon, to.Lat}},
		Costing:        "pedestrian",
		CostingOptions: map[string]any{"pedestrian": map[string]any{"shortest": true}},
		Units:          "kilometers",
	})
	if err != nil {
		return Route{}, err
	}

	var raw []byte
	var status int
	elapsed := make([]time.Duration, 0, v.samples)
	for range v.samples {
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, v.baseURL+"/route", bytes.NewReader(body))
		if err != nil {
			return Route{}, err
		}
		req.Header.Set("Content-Type", "application/json")
		start := time.Now()
		resp, err := v.client.Do(req)
		if err != nil {
			return Route{}, err
		}
		raw, err = io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		if err != nil {
			return Route{}, err
		}
		elapsed = append(elapsed, time.Since(start))
		status = resp.StatusCode
	}
	sort.Slice(elapsed, func(i, j int) bool { return elapsed[i] < elapsed[j] })
	median := elapsed[len(elapsed)/2]

	if status != http.StatusOK {
		var e valhallaError
		if json.Unmarshal(raw, &e) == nil && e.Error != "" {
			return Route{Elapsed: median}, &RouteError{Code: strconv.Itoa(e.ErrorCode), Message: e.Error}
		}
		return Route{Elapsed: median}, &RouteError{Code: strconv.Itoa(status), Message: string(raw)}
	}
	route, err := parseValhalla(raw)
	route.Elapsed = median
	return route, err
}

// parseValhalla は Valhalla の /route の応答を Route に直す。
func parseValhalla(raw []byte) (Route, error) {
	var res valhallaResponse
	if err := json.Unmarshal(raw, &res); err != nil {
		return Route{}, fmt.Errorf("valhalla: 応答が読めない: %w", err)
	}
	var route Route
	for _, leg := range res.Trip.Legs {
		// Valhalla の shape は 6 桁。5 桁で読むと座標が 10 倍になる。
		path, err := decodePolyline(leg.Shape, 6)
		if err != nil {
			return Route{}, err
		}
		route.Path = append(route.Path, path...)
		for _, m := range leg.Maneuvers {
			if m.Ferry {
				route.FerryM += m.Length * 1000
			}
		}
	}
	route.DistanceM = res.Trip.Summary.Length * 1000
	return route, nil
}
