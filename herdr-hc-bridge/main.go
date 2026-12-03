// Command herdr-hc-bridge shows the agents of every running herdr (TUI) session
// in the Herdr desktop app (hc).
//
//	sync [--once]             keep one read-only mirror terminal per herdr agent,
//	                          each in its own app Space named "<session> · <dir>"
//	mirror <session> <agent>  (run by sync) report the agent's state to hc and
//	                          show its screen; exits when the agent is gone
//
// Mirrors never send input to the agent. The app lists only terminals placed in
// a Space of its layout document (hc doc "herdr-app"), so sync adds a Space for
// each mirror and removes it once the mirror has ended. The IDs of the Spaces it
// created are kept in the state file, so Spaces made by hand are never touched.
package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

const (
	herdr     = "/opt/homebrew/bin/herdr"
	layoutDoc = "herdr-app"
)

var (
	home  = os.Getenv("HOME")
	hc    = filepath.Join(home, ".local/bin/herdr-core")
	state = filepath.Join(home, ".local/state/herdr-hc-bridge/spaces.json")

	unsafeChars = regexp.MustCompile(`[^a-z0-9_-]`)
	states      = map[string]bool{"idle": true, "working": true, "done": true, "blocked": true}
)

func output(stdin []byte, argv ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
	cmd.Stdin = bytes.NewReader(stdin)
	return cmd.Output()
}

func runJSON(v any, argv ...string) bool {
	out, err := output(nil, argv...)
	return err == nil && json.Unmarshal(out, v) == nil
}

// hcRPC sends one JSON-RPC request through `hc connect` and returns its result.
func hcRPC(method string, params any) (json.RawMessage, bool) {
	request, _ := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
	out, _ := output(append(request, '\n'), hc, "connect")
	for _, line := range bytes.Split(out, []byte("\n")) {
		var reply struct {
			ID     any             `json:"id"`
			Result json.RawMessage `json:"result"`
			Error  json.RawMessage `json:"error"`
		}
		if json.Unmarshal(line, &reply) != nil || reply.ID != float64(1) {
			continue
		}
		if reply.Error != nil {
			log.Printf("%s: %s", method, reply.Error)
		}
		return reply.Result, len(reply.Result) > 0 && string(reply.Result) != "null"
	}
	return nil, false
}

type agent struct {
	Name   string `json:"name"`
	Agent  string `json:"agent"`
	Cwd    string `json:"cwd"`
	Status string `json:"agent_status"`
	Title  string `json:"terminal_title_stripped"`
}

type session struct {
	name   string
	agents []agent
}

func herdrAgents() []session {
	var list struct {
		Sessions []struct {
			Name    string `json:"name"`
			Running bool   `json:"running"`
		} `json:"sessions"`
	}
	runJSON(&list, herdr, "session", "list", "--json")
	var sessions []session
	for _, s := range list.Sessions {
		if !s.Running {
			continue
		}
		var data struct {
			Result struct {
				Agents []agent `json:"agents"`
			} `json:"result"`
		}
		runJSON(&data, herdr, "--session", s.Name, "agent", "list")
		sessions = append(sessions, session{s.Name, data.Result.Agents})
	}
	return sessions
}

// baseName matches Python's os.path.basename: "" for a trailing slash.
func baseName(path string) string {
	return path[strings.LastIndex(path, "/")+1:]
}

// terminalName is the hc terminal name of the mirror of agentName in session.
func terminalName(session, base, agentName string) string {
	digest := sha1.Sum([]byte(session + "/" + agentName))
	name := unsafeChars.ReplaceAllString(strings.ToLower(session+"-"+base), "-")
	if len(name) > 27 {
		name = name[:27]
	}
	return name + "-" + hex.EncodeToString(digest[:])[:4]
}

// liveTerminal returns the address of the named hc terminal if it is live.
func liveTerminal(name string) string {
	var t struct {
		Address string `json:"address"`
		State   string `json:"state"`
	}
	if runJSON(&t, hc, "get", name, "--json") && t.State == "live" {
		return t.Address
	}
	return ""
}

// mirror is a live mirror terminal and the Space it belongs in.
type mirror struct {
	terminal, space, folder string
}

func ensureMirrors(self string) []mirror {
	var mirrors []mirror
	for _, s := range herdrAgents() {
		for _, a := range s.agents {
			cwd := a.Cwd
			if cwd == "" {
				cwd = home
			}
			base := baseName(cwd)
			if base == "" {
				base = a.Name
			}
			name := terminalName(s.name, base, a.Name)
			address := liveTerminal(name)
			if address == "" {
				output(nil, hc, "run", "--bg", "--no-parent", "--no-notify", "--rm",
					"--name", name, "--cwd", cwd, "--", self, "mirror", s.name, a.Name)
				address = liveTerminal(name)
			}
			if address != "" {
				mirrors = append(mirrors, mirror{address, s.name + " · " + base, cwd})
			}
		}
	}
	return mirrors
}

func randomID(prefix string) string {
	b := make([]byte, 16)
	rand.Read(b)
	return prefix + hex.EncodeToString(b)
}

type block struct {
	Content struct {
		Terminal string `json:"terminal"`
	} `json:"content"`
	ID   string `json:"id"`
	Type string `json:"type"`
}

type tab struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Root struct {
		Children []block `json:"children"`
		ID       string  `json:"id"`
		Type     string  `json:"type"`
	} `json:"root"`
}

type space struct {
	Folder string `json:"folder"`
	ID     string `json:"id"`
	Name   string `json:"name"`
	Tabs   []tab  `json:"tabs"`
}

func newSpace(m mirror) space {
	t := tab{ID: randomID("tb")}
	t.Root.ID, t.Root.Type = t.ID, "row"
	b := block{ID: randomID("p"), Type: "block"}
	b.Content.Terminal = m.terminal
	t.Root.Children = []block{b}
	return space{Folder: m.folder, ID: randomID("sp"), Name: m.space, Tabs: []tab{t}}
}

// spaceInfo reads a Space's id and the terminals of its tabs' top-level blocks.
func spaceInfo(raw json.RawMessage) (string, []string) {
	var s space
	json.Unmarshal(raw, &s)
	var terminals []string
	for _, t := range s.Tabs {
		for _, b := range t.Root.Children {
			terminals = append(terminals, b.Content.Terminal)
		}
	}
	return s.ID, terminals
}

// planSpaces drops owned Spaces that hold no live mirror, appends a new Space
// for every mirror not yet placed, and returns the new Space list, the ids to
// own afterwards, and whether the list changed. Other Spaces pass through
// byte for byte.
func planSpaces(spaces []json.RawMessage, owned []string, mirrors []mirror) ([]json.RawMessage, []string, bool) {
	live := map[string]bool{}
	for _, m := range mirrors {
		live[m.terminal] = true
	}
	kept := []json.RawMessage{}
	keep := []string{}
	placed := map[string]bool{}
	for _, raw := range spaces {
		id, terminals := spaceInfo(raw)
		switch {
		case !slices.Contains(owned, id):
		case slices.ContainsFunc(terminals, func(t string) bool { return live[t] }):
			keep = append(keep, id)
		default:
			continue
		}
		kept = append(kept, raw)
		for _, t := range terminals {
			placed[t] = true
		}
	}
	changed := len(kept) < len(spaces)
	for _, m := range mirrors {
		if placed[m.terminal] {
			continue
		}
		s := newSpace(m)
		raw, _ := json.Marshal(s)
		kept = append(kept, raw)
		keep = append(keep, s.ID)
		placed[m.terminal] = true
		changed = true
	}
	slices.Sort(keep)
	return kept, keep, changed
}

func syncLayout(mirrors []mirror) {
	result, ok := hcRPC("doc.get", map[string]any{"name": layoutDoc})
	var doc struct {
		Value   map[string]json.RawMessage `json:"value"`
		Version json.RawMessage            `json:"version"`
	}
	if !ok || json.Unmarshal(result, &doc) != nil || doc.Value == nil {
		return
	}
	var owned []string
	if data, err := os.ReadFile(state); err == nil {
		json.Unmarshal(data, &owned)
	}
	var spaces []json.RawMessage
	json.Unmarshal(doc.Value["spaces"], &spaces)
	kept, keep, changed := planSpaces(spaces, owned, mirrors)
	if changed {
		doc.Value["spaces"], _ = json.Marshal(kept)
		params := map[string]any{"name": layoutDoc, "value": doc.Value, "version": doc.Version}
		if _, ok := hcRPC("doc.set", params); !ok {
			return
		}
	}
	data, _ := json.Marshal(keep)
	os.MkdirAll(filepath.Dir(state), 0o755)
	if err := os.WriteFile(state, data, 0o644); err != nil {
		log.Print(err)
	}
}

func runSync(self string, once bool) {
	for {
		syncLayout(ensureMirrors(self))
		if once {
			return
		}
		time.Sleep(5 * time.Second)
	}
}

func runMirror(session, name string) {
	reported := ""
	for {
		var data struct {
			Result struct {
				Agent *agent `json:"agent"`
			} `json:"result"`
		}
		runJSON(&data, herdr, "--session", session, "agent", "get", name)
		a := data.Result.Agent
		if a == nil {
			return
		}
		st := a.Status
		if !states[st] {
			st = "idle"
		}
		var out strings.Builder
		if st != reported {
			app := a.Agent
			if app == "" {
				app = "agent"
			}
			fmt.Fprintf(&out, "\033]7501;state=%s:app=%s\007", st, app)
			reported = st
		}
		screen, _ := output(nil, herdr, "--session", session, "agent", "read", name,
			"--source", "visible", "--format", "ansi")
		title := a.Title
		if title == "" {
			title = name
		}
		fmt.Fprintf(&out, "\033[H\033[2J[%s] %s | %s | read-only\n%s", session, title, st, screen)
		os.Stdout.WriteString(out.String())
		time.Sleep(2 * time.Second)
	}
}

func main() {
	args := os.Args[1:]
	switch {
	case len(args) == 3 && args[0] == "mirror":
		runMirror(args[1], args[2])
	case len(args) > 0 && args[0] == "sync":
		self, err := os.Executable()
		if err != nil {
			log.Fatal(err)
		}
		runSync(self, slices.Contains(args, "--once"))
	default:
		fmt.Fprintln(os.Stderr, "usage: herdr-hc-bridge sync [--once] | mirror <session> <agent>")
		os.Exit(1)
	}
}
