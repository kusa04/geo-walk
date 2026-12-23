package main

import (
	"errors"
	"math"
)

// Point は 1 点。API(api/main.tsp)と同じく、経度、緯度の順に持つ。
type Point struct {
	Lon float64 `json:"lon"`
	Lat float64 `json:"lat"`
}

// LonLat は折れ線の 1 点。API の path と同じ [経度, 緯度]。
type LonLat [2]float64

const earthRadiusM = 6371008.8

// haversineM は 2 点のあいだの大圏距離(m)。
func haversineM(a, b LonLat) float64 {
	rad := math.Pi / 180
	dLat := (b[1] - a[1]) * rad
	dLon := (b[0] - a[0]) * rad
	h := math.Sin(dLat/2)*math.Sin(dLat/2) +
		math.Cos(a[1]*rad)*math.Cos(b[1]*rad)*math.Sin(dLon/2)*math.Sin(dLon/2)
	return 2 * earthRadiusM * math.Asin(math.Min(1, math.Sqrt(h)))
}

// pathLengthM は折れ線の長さ(m)。
func pathLengthM(path []LonLat) float64 {
	var sum float64
	for i := 1; i < len(path); i++ {
		sum += haversineM(path[i-1], path[i])
	}
	return sum
}

// decodePolyline は符号化された polyline を [経度, 緯度] の列に直す。
// precision は小数の桁数。Valhalla は 6、Google や OSRM の既定は 5。
// 桁を取り違えると座標が 10 倍ずれるので、呼ぶ側が必ず指定する。
func decodePolyline(encoded string, precision int) ([]LonLat, error) {
	factor := math.Pow10(precision)
	var path []LonLat
	var lat, lon int64
	i := 0
	next := func() (int64, error) {
		var result int64
		var shift uint
		for {
			if i >= len(encoded) {
				return 0, errors.New("polyline が途中で切れている")
			}
			b := int64(encoded[i]) - 63
			i++
			if b < 0 {
				return 0, errors.New("polyline に使えない文字がある")
			}
			result |= (b & 0x1f) << shift
			shift += 5
			if b < 0x20 {
				break
			}
		}
		if result&1 != 0 {
			return ^(result >> 1), nil
		}
		return result >> 1, nil
	}
	for i < len(encoded) {
		dLat, err := next()
		if err != nil {
			return nil, err
		}
		dLon, err := next()
		if err != nil {
			return nil, err
		}
		lat += dLat
		lon += dLon
		path = append(path, LonLat{float64(lon) / factor, float64(lat) / factor})
	}
	return path, nil
}
