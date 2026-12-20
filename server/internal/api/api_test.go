package api

import (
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
		{http.MethodGet, "/streetview", http.StatusNotImplemented},
		{http.MethodGet, "/region", http.StatusNotImplemented},
		{http.MethodGet, "/spawn", http.StatusMethodNotAllowed},
		{http.MethodGet, "/legs", http.StatusMethodNotAllowed},
		{http.MethodPost, "/journey", http.StatusNotFound},
		{http.MethodGet, "/graph", http.StatusNotFound},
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
