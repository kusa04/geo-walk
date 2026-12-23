package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRoutes(t *testing.T) {
	tests := []struct {
		method string
		path   string
		want   int
	}{
		{http.MethodGet, "/healthz", http.StatusOK},
		{http.MethodPost, "/spawn", http.StatusNotImplemented},
		{http.MethodPost, "/legs", http.StatusNotImplemented},
		{http.MethodPost, "/pois", http.StatusNotImplemented},
		{http.MethodGet, "/region", http.StatusNotImplemented},
		{http.MethodGet, "/spawn", http.StatusMethodNotAllowed},
		{http.MethodGet, "/legs", http.StatusMethodNotAllowed},
		{http.MethodPost, "/journey", http.StatusNotFound},
		{http.MethodGet, "/graph", http.StatusNotFound},
		{http.MethodGet, "/streetview", http.StatusNotFound},
		{http.MethodGet, "/unknown", http.StatusNotFound},
	}

	h := NewHandler()
	for _, tt := range tests {
		t.Run(tt.method+" "+tt.path, func(t *testing.T) {
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, httptest.NewRequest(tt.method, tt.path, nil))
			if rec.Code != tt.want {
				t.Errorf("status = %d, want %d", rec.Code, tt.want)
			}
		})
	}
}

// エラーの形は api/main.tsp の Failure と揃える。
func TestErrorBody(t *testing.T) {
	rec := httptest.NewRecorder()
	NewHandler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/spawn", nil))

	var got map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatalf("body is not JSON: %v", err)
	}
	if got["error"] != "not_implemented" || got["message"] == "" {
		t.Errorf("body = %v, want error=not_implemented and a message", got)
	}
}
