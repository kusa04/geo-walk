package main

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"time"

	"gopkg.in/dnaeon/go-vcr.v4/pkg/cassette"
	"gopkg.in/dnaeon/go-vcr.v4/pkg/recorder"
)

// recordedDurationHeader は、再生した応答に付ける印。録ったときにかかった時間(ms)を入れる。
const recordedDurationHeader = "X-Recorded-Duration-Ms"

// keyParams は、URL に API キーを載せるクエリの名前。cassette には値を残さない。
var keyParams = []string{"apiKey", "api_key", "key"}

var errNoCassette = errors.New("録った応答(cassette)がなく、API キーもない")

// newCassetteClient は、外部 API の応答を cassettes/<name>.yaml に録り、あれば再生する HTTP クライアントを返す。
// キーがあるときは、録っていないリクエストだけを実際に送って録り足す。
// キーがないときは、再生だけを行う。
// 返す stop は、終わるときに必ず呼ぶ(ここで cassette がファイルに書かれる)。
func newCassetteClient(name string, hasKey bool) (*http.Client, func() error, error) {
	path := "cassettes/" + name
	mode := recorder.ModeReplayWithNewEpisodes
	if !hasKey {
		if _, err := os.Stat(path + ".yaml"); err != nil {
			return nil, nil, errNoCassette
		}
		mode = recorder.ModeReplayOnly
	}
	// この実行で実際に送って録ったもの。go-vcr は、録った直後の応答も再生と同じ道を通して返すので、
	// 印を付けるのは、ファイルから読んだものだけにする。
	live := map[int]bool{}
	rec, err := recorder.New(path,
		recorder.WithMode(mode),
		// 再生のたびに、録ったときと同じ時間を待つことはしない。時間は header で渡す。
		recorder.WithSkipRequestLatency(true),
		recorder.WithReplayableInteractions(true),
		recorder.WithMatcher(matchIgnoringKey),
		recorder.WithHook(func(i *cassette.Interaction) error {
			live[i.ID] = true
			return scrubAndFilter(i)
		}, recorder.AfterCaptureHook),
		recorder.WithHook(func(i *cassette.Interaction) error {
			if live[i.ID] {
				return nil
			}
			return stampDuration(i)
		}, recorder.BeforeResponseReplayHook),
	)
	if err != nil {
		return nil, nil, err
	}
	client := &http.Client{Transport: userAgent{rec}, Timeout: 60 * time.Second}
	return client, rec.Stop, nil
}

// userAgent は、外部 API へのリクエストに、どこから来たかが分かる User-Agent を付ける。
type userAgent struct{ next http.RoundTripper }

func (u userAgent) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.Header.Get("User-Agent") == "" {
		r = r.Clone(r.Context())
		r.Header.Set("User-Agent", "spawnwalk-routing-spike")
	}
	return u.next.RoundTrip(r)
}

// scrubAndFilter は、録る前に API キーを消す。
// キーや回数の上限が原因の失敗(401・403・429)と、やり直せば通る失敗(5xx)は録らない。
// 経路が引けないという答え(400・404 など)は、比べたい結果なので録る。
func scrubAndFilter(i *cassette.Interaction) error {
	i.Request.Headers.Del("Authorization")
	i.Request.URL = stripKey(i.Request.URL)
	for _, p := range keyParams {
		i.Request.Form.Del(p)
	}
	switch code := i.Response.Code; {
	case code == http.StatusUnauthorized, code == http.StatusForbidden, code == http.StatusTooManyRequests, code >= 500:
		i.DiscardOnSave = true
	}
	return nil
}

// stampDuration は、再生する応答に、録ったときの応答時間を付ける。
func stampDuration(i *cassette.Interaction) error {
	if i.Response.Headers == nil {
		i.Response.Headers = http.Header{}
	}
	ms := float64(i.Response.Duration) / float64(time.Millisecond)
	i.Response.Headers.Set(recordedDurationHeader, strconv.FormatFloat(ms, 'f', 1, 64))
	return nil
}

// matchIgnoringKey は、API キーを除いて、メソッド・URL・本文が同じなら同じリクエストとみなす。
func matchIgnoringKey(r *http.Request, i cassette.Request) bool {
	if r.Method != i.Method || stripKey(r.URL.String()) != stripKey(i.URL) {
		return false
	}
	var body []byte
	if r.GetBody != nil {
		rc, err := r.GetBody()
		if err != nil {
			return false
		}
		body, err = io.ReadAll(rc)
		_ = rc.Close()
		if err != nil {
			return false
		}
	}
	return bytes.Equal(body, []byte(i.Body))
}

// stripKey は、URL のクエリから API キーの値を消す。
func stripKey(raw string) string {
	u, err := url.Parse(raw)
	if err != nil {
		return raw
	}
	q := u.Query()
	for _, p := range keyParams {
		if q.Has(p) {
			q.Set(p, "REDACTED")
		}
	}
	u.RawQuery = q.Encode()
	return u.String()
}

// elapsedOf は応答時間を返す。再生した応答なら、録ったときの時間を返す。
func elapsedOf(resp *http.Response, measured time.Duration) (time.Duration, bool) {
	if v := resp.Header.Get(recordedDurationHeader); v != "" {
		if ms, err := strconv.ParseFloat(v, 64); err == nil {
			return time.Duration(ms * float64(time.Millisecond)), true
		}
	}
	return measured, false
}
