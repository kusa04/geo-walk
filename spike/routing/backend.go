package main

import (
	"context"
	"fmt"
	"time"
)

// Route は、経路探索の答えを API の leg の形(path と distance_m)に直したもの。
// どの backend の adapter も、この形で返す。
type Route struct {
	// Path は [経度, 緯度] の列。
	Path []LonLat
	// DistanceM は backend が答えた道のり(m)。
	DistanceM float64
	// FerryM は、そのうちフェリーに乗っている区間の長さ(m)。
	FerryM float64
	// Elapsed は backend が答えるまでの時間。
	Elapsed time.Duration
	// Replayed は、cassette に録った応答を再生したとき true。
	Replayed bool
}

// Backend は経路探索の候補 1 つ。
type Backend interface {
	Info() BackendInfo
	// Route は from から to へ、徒歩で距離だけを見た経路を引く。
	Route(ctx context.Context, from, to Point) (Route, error)
}

// BackendInfo は、UI に出す候補の説明。
type BackendInfo struct {
	ID    string `json:"id"`
	Label string `json:"label"`
	// Kind は "self-hosted" か "external"。
	Kind string `json:"kind"`
	// Costing は、距離だけの経路にどう揃えたか。
	Costing string `json:"costing"`
	// Snapping は、道から離れた点の扱いの既定。
	Snapping string `json:"snapping"`
	// Terms は、保存と利用の条件の要点。
	Terms string `json:"terms"`
	// Attribution は、線を出すときに要る出典の表記。
	Attribution string `json:"attribution"`
	// Available が false のとき、Unavailable に理由が入る(キーがない、など)。
	Available   bool   `json:"available"`
	Unavailable string `json:"unavailable,omitempty"`
}

// RouteError は、backend が経路を引けなかったときの理由。
type RouteError struct {
	// Code は backend のエラーコード。ないときは HTTP のステータス。
	Code string
	// Message は backend の説明。
	Message string
}

func (e *RouteError) Error() string {
	return fmt.Sprintf("%s: %s", e.Code, e.Message)
}
