// Package api は spawnwalk サーバーの HTTP ルーティングを定義する。
package api

import (
	"encoding/json"
	"net/http"
)

// NewHandler は全エンドポイントを登録した http.Handler を返す。
func NewHandler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", handleHealthz)
	mux.HandleFunc("POST /spawn", notImplemented)
	mux.HandleFunc("POST /legs", notImplemented)
	mux.HandleFunc("POST /pois", notImplemented)
	mux.HandleFunc("GET /region", notImplemented)
	return mux
}

func handleHealthz(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// notImplemented は未実装のエンドポイントが返す仮の応答。
func notImplemented(w http.ResponseWriter, _ *http.Request) {
	writeError(w, http.StatusNotImplemented, "not_implemented", "not implemented")
}

// errorBody はエラーの応答の形。api/main.tsp の Failure と揃える。
type errorBody struct {
	// Error は、アプリが分岐に使うコード。
	Error string `json:"error"`
	// Message は、人が読むための説明。
	Message string `json:"message"`
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, errorBody{Error: code, Message: message})
}

func writeJSON(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}
