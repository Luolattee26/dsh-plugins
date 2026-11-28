package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/klauspost/compress/zstd"
)

// zstdFrame 用真实编码器造一段合法 zstd 数据。
func zstdFrame(t *testing.T, s string) []byte {
	t.Helper()
	var buf bytes.Buffer
	enc, err := zstd.NewWriter(&buf)
	if err != nil {
		t.Fatalf("NewWriter: %v", err)
	}
	if _, err := enc.Write([]byte(s)); err != nil {
		t.Fatalf("Write: %v", err)
	}
	if err := enc.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	return buf.Bytes()
}

func TestFirstLineFromZstd(t *testing.T) {
	line1 := `{"type":"session_meta","payload":{"cwd":"/a/b"}}`
	full := line1 + "\n" + `{"type":"response_item"}` + "\n"

	t.Run("完整数据取首行", func(t *testing.T) {
		got, err := firstLineFromZstd(zstdFrame(t, full))
		if err != "" {
			t.Fatalf("unexpected err: %s", err)
		}
		if got != line1 {
			t.Fatalf("got %q want %q", got, line1)
		}
	})

	t.Run("截断数据仍能取到完整首行", func(t *testing.T) {
		// 截断是核心场景：只读前 128 KB 时压缩流必然被切断。
		//
		// 但不能用随机数据造样本：zstd 按块编码，不可压缩内容的截断点在块中间时
		// 一个字节都解不出来，测到的是假场景。真实 rollout 是重复度很高的 JSONL，
		// 首块解压后就是 MB 级文本，截断点仍远在首行之后。
		var sb bytes.Buffer
		sb.WriteString(line1 + "\n")
		for i := 0; i < 20000; i++ {
			// 每行有唯一编号：结构重复（可压缩）但内容有差异，贴近真实 rollout
			sb.WriteString(fmt.Sprintf(
				`{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"text","text":"record %d of the session"}]}}`+"\n", i))
		}
		raw := zstdFrame(t, sb.String())
		if len(raw) < 4000 {
			t.Fatalf("压缩后仍过小: %d", len(raw))
		}
		got, err := firstLineFromZstd(raw[:len(raw)/2])
		if err != "" {
			t.Fatalf("截断流应仍能取出首行，却报错: %s", err)
		}
		if got != line1 {
			t.Fatalf("got %q want %q", got, line1)
		}
	})

	t.Run("损坏数据必须报错而非返回空", func(t *testing.T) {
		corrupt := []byte{0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00, 0x00, 0x00}
		got, err := firstLineFromZstd(corrupt)
		if err == "" {
			t.Fatalf("损坏数据未报错，返回 %q（会被误当作「无记录」）", got)
		}
	})
}

func TestFirstRecordParsesSessionMeta(t *testing.T) {
	dir := t.TempDir()
	meta := `{"timestamp":"2026-11-28T00:00:00Z","ordinal":0,"type":"session_meta","payload":{"cwd":"E:\\proj","session_id":"abc","cli_version":"1.2.3"}}`
	body := meta + "\n" + `{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"text","text":"hi"}]}}`

	plain := filepath.Join(dir, "a.jsonl")
	if err := os.WriteFile(plain, []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
	got, err := firstRecord(plain)
	if err != nil {
		t.Fatalf("plain: %v", err)
	}
	if got == nil || got.Cwd != `E:\proj` {
		t.Fatalf("plain meta 解析错误: %+v", got)
	}

	zst := filepath.Join(dir, "b.jsonl.zst")
	if err := os.WriteFile(zst, zstdFrame(t, body), 0o600); err != nil {
		t.Fatal(err)
	}
	got, err = firstRecord(zst)
	if err != nil {
		t.Fatalf("zst: %v", err)
	}
	if got == nil || got.Cwd != `E:\proj` || got.SessionID != "abc" {
		t.Fatalf("zst meta 解析错误: %+v", got)
	}
}

func TestSamePath(t *testing.T) {
	dir := t.TempDir()
	cases := []struct {
		a, b string
		want bool
	}{
		{"", "", false},
		{dir, dir, true},
		{dir, "", false},
		{dir, filepath.Join(dir, "."), true},
		{filepath.Join(dir, "x"), filepath.Join(dir, "y"), false},
	}
	for _, c := range cases {
		if got := samePath(c.a, c.b); got != c.want {
			t.Errorf("samePath(%q,%q)=%v want %v", c.a, c.b, got, c.want)
		}
	}
}

func TestContentText(t *testing.T) {
	cases := []struct{ raw, want string }{
		{`[{"type":"text","text":"a"},{"type":"text","text":"b"}]`, "a\nb"},
		{`"plain"`, "plain"},
		{``, ""},
		{`[{"type":"image"}]`, ""},
	}
	for _, c := range cases {
		if got := contentText(json.RawMessage(c.raw)); got != c.want {
			t.Errorf("contentText(%s)=%q want %q", c.raw, got, c.want)
		}
	}
}

// TestExitCodes 守住「参数错误不能返回 0」这条——之前踩过。
func TestExitCodes(t *testing.T) {
	cases := []struct {
		argv []string
		want int
	}{
		{[]string{"badcmd"}, exitBadArg},
		{[]string{"pick"}, exitBadArg},
		{[]string{"pick", "--root", "x", "--mode", "foo"}, exitBadArg},
		{[]string{"read", "--file", "/nonexistent/x.jsonl"}, exitBadRead},
		{[]string{"read", "--file", "x", "--with-reasoning"}, exitBadArg},
		{[]string{"read", "--file", "x", "--nonsense"}, exitBadArg},
	}
	for _, c := range cases {
		// 重定向 stdout，避免测试输出被 JSON 淹没
		old := os.Stdout
		r, w, _ := os.Pipe()
		os.Stdout = w
		got := run(c.argv)
		w.Close()
		os.Stdout = old
		var buf bytes.Buffer
		_, _ = buf.ReadFrom(r)
		if got != c.want {
			t.Errorf("run(%v)=%d want %d", c.argv, got, c.want)
		}
	}
}
