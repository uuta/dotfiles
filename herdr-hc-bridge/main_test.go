package main

import (
	"encoding/json"
	"regexp"
	"slices"
	"testing"
)

// Expected values come from the Python bridge's naming code.
func TestTerminalName(t *testing.T) {
	cases := []struct{ session, cwd, agent, want string }{
		{"uuter", "/Users/yutaaoki/SpeakGain/.worktrees/1161", "eng-a89d1f511901440ba191e35846a1", "uuter-1161-7895"},
		{"uuter", "/Users/yutaaoki/SpeakGain/.worktrees/1162", "eng-5ebdf070b8b74e8298fc98b48a89", "uuter-1162-c3a8"},
		{"My Session", "/Users/x/Some.Very_Long Directory-Name", "Agent 1", "my-session-some-very_long-d-7733"},
		{"default", "/Users/x/proj/", "claude", "default-claude-8e0d"},
		{"s", "/", "a", "s-a-d8da"},
		{"Dev", "/tmp/日本語", "x", "dev-----41ab"},
	}
	for _, c := range cases {
		base := baseName(c.cwd)
		if base == "" {
			base = c.agent
		}
		if got := terminalName(c.session, base, c.agent); got != c.want {
			t.Errorf("terminalName(%q, %q, %q) = %q, want %q", c.session, base, c.agent, got, c.want)
		}
	}
}

func rawSpace(id, terminal, extra string) json.RawMessage {
	return json.RawMessage(`{"folder":"/f","id":"` + id + `","name":"","tabs":[{"id":"tbx","name":"","root":{"children":[{"content":{"terminal":"` +
		terminal + `"},"id":"px","type":"block"}],"id":"tbx","type":"row"}}]` + extra + `}`)
}

func TestPlanSpaces(t *testing.T) {
	foreign := rawSpace("spForeign", "t1", `,"extra":{"big":12345678901234567890,"f":1e300,"s":"<&>"}`)
	foreignHoldingMirror := rawSpace("spHand", "t13", "")
	ownedLive := rawSpace("spLive", "t11", "")
	ownedDead := rawSpace("spDead", "t99", "")
	spaces := []json.RawMessage{foreign, ownedLive, ownedDead, foreignHoldingMirror}
	owned := []string{"spLive", "spDead", "spGone"}
	mirrors := []mirror{
		{"t11", "uuter · 1161", "/w/1161"},
		{"t12", "uuter · 1162", "/w/1162"},
		{"t13", "uuter · 1163", "/w/1163"},
	}

	kept, keep, changed := planSpaces(spaces, owned, mirrors)
	if !changed {
		t.Fatal("changed = false, want true")
	}
	if len(kept) != 4 {
		t.Fatalf("got %d spaces, want 4", len(kept))
	}
	for i, want := range []json.RawMessage{foreign, ownedLive, foreignHoldingMirror} {
		if string(kept[i]) != string(want) {
			t.Errorf("space %d changed:\n got %s\nwant %s", i, kept[i], want)
		}
	}

	var added map[string]any
	if err := json.Unmarshal(kept[3], &added); err != nil {
		t.Fatal(err)
	}
	id, terminals := spaceInfo(kept[3])
	if !slices.Equal(terminals, []string{"t12"}) {
		t.Errorf("added space terminals = %v, want [t12]", terminals)
	}
	tab := added["tabs"].([]any)[0].(map[string]any)
	block := tab["root"].(map[string]any)["children"].([]any)[0].(map[string]any)
	hex32 := `[0-9a-f]{32}$`
	for value, pattern := range map[string]string{id: "^sp" + hex32, tab["id"].(string): "^tb" + hex32, block["id"].(string): "^p" + hex32} {
		if !regexp.MustCompile(pattern).MatchString(value) {
			t.Errorf("id %q does not match %s", value, pattern)
		}
	}
	want := `{"folder":"/w/1162","id":"ID","name":"uuter · 1162","tabs":[{"id":"TAB","name":"","root":{"children":[{"content":{"terminal":"t12"},"id":"BLOCK","type":"block"}],"id":"TAB","type":"row"}}]}`
	got := regexp.MustCompile(`"`+id+`"`).ReplaceAllString(string(kept[3]), `"ID"`)
	got = regexp.MustCompile(`"`+tab["id"].(string)+`"`).ReplaceAllString(got, `"TAB"`)
	got = regexp.MustCompile(`"`+block["id"].(string)+`"`).ReplaceAllString(got, `"BLOCK"`)
	if got != want {
		t.Errorf("added space:\n got %s\nwant %s", got, want)
	}

	wantKeep := []string{id, "spLive"}
	slices.Sort(wantKeep)
	if !slices.Equal(keep, wantKeep) {
		t.Errorf("owned ids = %v, want %v", keep, wantKeep)
	}
}

func TestPlanSpacesSteady(t *testing.T) {
	spaces := []json.RawMessage{rawSpace("spA", "t1", ""), rawSpace("spLive", "t11", "")}
	kept, keep, changed := planSpaces(spaces, []string{"spLive", "spGone"}, []mirror{{"t11", "s · d", "/d"}})
	if changed || !slices.Equal(keep, []string{"spLive"}) || len(kept) != 2 {
		t.Errorf("changed=%v keep=%v len=%d, want false [spLive] 2", changed, keep, len(kept))
	}
}

func TestPlanSpacesAllRemovedEncodesEmptyList(t *testing.T) {
	kept, keep, changed := planSpaces([]json.RawMessage{rawSpace("spDead", "t9", "")}, []string{"spDead"}, nil)
	data, _ := json.Marshal(kept)
	ids, _ := json.Marshal(keep)
	if !changed || string(data) != "[]" || string(ids) != "[]" {
		t.Errorf("changed=%v spaces=%s ids=%s, want true [] []", changed, data, ids)
	}
}

// The layout document is decoded the way syncLayout does it; fields other than
// spaces must come back unchanged.
func TestLayoutRoundTripKeepsUnknownFields(t *testing.T) {
	in := `{"value":{"spaces":[],"theme":{"n":12345678901234567890,"x":[1,null,"·"]},"z":1.5e300},"version":7}`
	var doc struct {
		Value   map[string]json.RawMessage `json:"value"`
		Version json.RawMessage            `json:"version"`
	}
	if err := json.Unmarshal([]byte(in), &doc); err != nil {
		t.Fatal(err)
	}
	doc.Value["spaces"], _ = json.Marshal([]json.RawMessage{rawSpace("spA", "t1", "")})
	out, _ := json.Marshal(map[string]any{"value": doc.Value, "version": doc.Version})
	want := `{"value":{"spaces":[` + string(rawSpace("spA", "t1", "")) + `],"theme":{"n":12345678901234567890,"x":[1,null,"·"]},"z":1.5e300},"version":7}`
	if string(out) != want {
		t.Errorf("round trip:\n got %s\nwant %s", out, want)
	}
}
