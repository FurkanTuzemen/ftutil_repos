package pb

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

type wanState struct {
	Order  []string `json:"order"`
	Online []string `json:"online"`
	Active string   `json:"active"`
	Radio  string   `json:"radio"`
}

func validOrder(links []string) bool {
	seen := map[string]bool{}
	for _, link := range links {
		switch link {
		case "cell", "wan", "cellwifi", "wifibak":
		default:
			return false
		}
		if seen[link] {
			return false
		}
		seen[link] = true
	}
	return seen["cell"] && seen["wan"] && (!seen["cellwifi"] || seen["wifibak"])
}

func wanCall(ctx context.Context, command string) ([]byte, error) {
	limit := 22 * time.Second
	if command == "measure" {
		// Two paths per ISP, each with a 4 s ping and two 7 s transfers.
		limit = 42 * time.Second
	}
	ctx, cancel := context.WithTimeout(ctx, limit)
	defer cancel()
	return exec.CommandContext(ctx, "/usr/local/bin/upsnap-wan", command).Output()
}

func readWAN(ctx context.Context) (wanState, error) {
	state := wanState{Online: []string{}}
	output, err := wanCall(ctx, "status")
	if err != nil {
		return state, err
	}
	for _, line := range strings.Split(string(output), "\n") {
		f := strings.Fields(line)
		if len(f) < 2 {
			continue
		}
		switch f[0] {
		case "order":
			state.Order = f[1:]
		case "online":
			state.Online = append(state.Online, f[1])
		case "active":
			state.Active = f[1]
		}
	}
	if !validOrder(state.Order) {
		return state, errors.New("invalid WAN configuration")
	}
	if raw, err := os.ReadFile("/run/ftlan-wifi-active"); err == nil {
		state.Radio = strings.TrimSpace(string(raw))
	}
	return state, nil
}

type wanSample struct {
	Download *float64 `json:"download"`
	Upload   *float64 `json:"upload"`
	Ping     *float64 `json:"ping"`
}

func reading(value string) *float64 {
	n, err := strconv.ParseFloat(value, 64)
	if err != nil || n < 0 || math.IsNaN(n) || math.IsInf(n, 0) {
		return nil
	}
	return &n
}

func parseSamples(output []byte) map[string]wanSample {
	samples := make(map[string]wanSample)
	for _, line := range strings.Split(string(output), "\n") {
		fields := strings.Fields(line)
		if len(fields) != 5 || fields[0] != "sample" {
			continue
		}
		switch fields[1] {
		case "cell", "wan", "wifibak", "cellwifi":
			samples[fields[1]] = wanSample{reading(fields[2]), reading(fields[3]), reading(fields[4])}
		}
	}
	return samples
}

// Status polling and order changes must never start a metered transfer.
func measureWAN(e *core.RequestEvent) error {
	e.Response.Header().Set("Cache-Control", "no-store")
	output, err := wanCall(e.Request.Context(), "measure")
	if err != nil {
		return apis.NewInternalServerError("Connection tests unavailable. Try again shortly.", nil)
	}
	return e.JSON(http.StatusOK, parseSamples(output))
}

func wanHandler(e *core.RequestEvent) error {
	ctx := e.Request.Context()
	e.Response.Header().Set("Cache-Control", "no-store")
	if e.Request.Method == http.MethodPost {
		var payload struct {
			Order []string `json:"order"`
		}
		body := http.MaxBytesReader(e.Response, e.Request.Body, 1024)
		if json.NewDecoder(body).Decode(&payload) != nil || !validOrder(payload.Order) {
			return apis.NewBadRequestError("Invalid priority order.", nil)
		}
		if _, err := wanCall(ctx, "order-"+strings.Join(payload.Order, "-")); err != nil {
			return apis.NewBadRequestError("The router could not apply this order. Refresh and retry.", nil)
		}
	}
	state, err := readWAN(ctx)
	if err != nil {
		return apis.NewInternalServerError("Cannot read the router status.", nil)
	}
	return e.JSON(http.StatusOK, state)
}
