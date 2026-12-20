package pb

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"os/exec"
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
	ctx, cancel := context.WithTimeout(ctx, 22*time.Second)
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
