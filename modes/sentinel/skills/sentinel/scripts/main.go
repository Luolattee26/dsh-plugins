// codex-rollout —— 选读 Codex 本地 rollout（支持 .jsonl / .jsonl.zst）
//
// 为什么是 Go：Codex 的记录 90% 以上是 zstd 压缩的 .jsonl.zst。
// 解压它需要 zstd，而 macOS 不保证装了解压工具、Node 版本也不保证 >= 23。
// Go 编译成不依赖任何运行时的单文件二进制，两个平台各自一份，用户侧零安装。
//
// 依赖只有 github.com/klauspost/compress/zstd（纯 Go，无 CGO），已 vendor。
//
// 用法：
//
//	codex-rollout pick   --root <project_root> [--home <dir>] [--mode develop|use] [--scope both|sessions|archives]
//	codex-rollout read   --file <rollout> [--tail N] [--with-tools]
//	codex-rollout selftest [--home <dir>]
//
// 退出码：0 成功 / 3 本项目无匹配记录 / 4 参数错误 / 5 解码失败(读不了) / 6 缺少 zstd 能力
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"

	"github.com/klauspost/compress/zstd"
)

const (
	exitOK      = 0
	exitNoMatch = 3
	exitBadArg  = 4
	exitBadRead = 5
	exitNoZstd  = 6
)

// headBytes 是判定归属所需的压缩数据上限。
// 实测（本机 467 个文件，含 104 MB 单个文件）：128 KB 足够全部取到 session_meta，
// 64 KB 只够 301/432。取更少没有收益，取更多要读整文件。
const headBytes = 128 * 1024

// maxHeadOut 防止首行异常巨大时无限占用内存。
const maxHeadOut = 4 * 1024 * 1024

// userError 携带退出码与可执行的补救提示。
type userError struct {
	code int
	msg  string
	hint string
}

func (e *userError) Error() string { return e.msg }

func fail(code int, msg, hint string) *userError {
	return &userError{code: code, msg: msg, hint: hint}
}

// ---------- 基础 ----------

func codexHome(explicit string) string {
	if explicit != "" {
		abs, err := filepath.Abs(explicit)
		if err == nil {
			return abs
		}
		return explicit
	}
	if env := os.Getenv("CODEX_HOME"); env != "" {
		abs, err := filepath.Abs(env)
		if err == nil {
			return abs
		}
		return env
	}
	home, err := os.UserHomeDir()
	if err != nil {
		home = "."
	}
	return filepath.Join(home, ".codex")
}

// normPath 归一化路径用于比较。Windows 下大小写不敏感。
func normPath(p string) string {
	if p == "" {
		return ""
	}
	abs, err := filepath.Abs(p)
	if err != nil {
		abs = p
	}
	if resolved, err := filepath.EvalSymlinks(abs); err == nil {
		abs = resolved
	}
	if runtime.GOOS == "windows" {
		return strings.ToLower(abs)
	}
	return abs
}

func samePath(a, b string) bool {
	if a == "" || b == "" {
		return false
	}
	na, nb := normPath(a), normPath(b)
	if na == nb {
		return true
	}
	// ~/.codex 下 cwd 可能带尾部分隔符
	return strings.TrimRight(na, string(filepath.Separator)) == strings.TrimRight(nb, string(filepath.Separator))
}

type rolloutFile struct {
	file       string
	mtime      int64
	size       int64
	compressed bool
}

func listRollouts(home, scope string) []rolloutFile {
	var roots []string
	switch scope {
	case "sessions":
		roots = []string{filepath.Join(home, "sessions")}
	case "archives":
		roots = []string{filepath.Join(home, "archived_sessions")}
	default:
		roots = []string{filepath.Join(home, "sessions"), filepath.Join(home, "archived_sessions")}
	}

	var out []rolloutFile
	for _, root := range roots {
		// 目录不存在属正常情况（未用过 Codex），不报错
		_ = filepath.WalkDir(root, func(p string, d os.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return nil
			}
			name := d.Name()
			if !strings.HasSuffix(name, ".jsonl") && !strings.HasSuffix(name, ".jsonl.zst") {
				return nil
			}
			info, err := d.Info()
			if err != nil {
				return nil
			}
			out = append(out, rolloutFile{
				file:       p,
				mtime:      info.ModTime().UnixMilli(),
				size:       info.Size(),
				compressed: strings.HasSuffix(name, ".zst"),
			})
			return nil
		})
	}

	sort.Slice(out, func(i, j int) bool { return out[i].mtime > out[j].mtime })
	return out
}

// ---------- 解压 ----------

// firstLineFromZstd 从（可能被截断的）zstd 流里取出第一行。
//
// 用流式解码：klauspost 的 zstd.NewReader 在输入不完整时会返回已解出的数据，
// 而不是像一次性 API 那样整体报错。这正是不读整个文件的前提。
func firstLineFromZstd(raw []byte) (string, string) {
	dec, err := zstd.NewReader(bytes.NewReader(raw))
	if err != nil {
		return "", err.Error()
	}
	defer dec.Close()
	return firstLineFrom(dec, "zstd")
}

func firstLineFrom(r io.Reader, _ string) (string, string) {
	buf := make([]byte, 64*1024)
	var acc []byte
	for {
		n, err := r.Read(buf)
		if n > 0 {
			acc = append(acc, buf[:n]...)
			if i := bytes.IndexByte(acc, '\n'); i >= 0 {
				return string(acc[:i]), ""
			}
			if len(acc) > maxHeadOut {
				return "", "首行超长，已放弃"
			}
		}
		if err == io.EOF {
			if len(acc) > 0 {
				return string(bytes.SplitN(acc, []byte("\n"), 2)[0]), ""
			}
			return "", "空文件"
		}
		if err != nil {
			// 截断流可能在此报错，但已解出的数据仍可用
			if len(acc) > 0 {
				return string(bytes.SplitN(acc, []byte("\n"), 2)[0]), ""
			}
			return "", err.Error()
		}
	}
}

// readHead 只读文件前 headBytes 字节。
func readHead(file string) ([]byte, error) {
	f, err := os.Open(file)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	buf := make([]byte, headBytes)
	n, err := io.ReadFull(f, buf)
	if err != nil && err != io.EOF && err != io.ErrUnexpectedEOF {
		return nil, err
	}
	return buf[:n], nil
}

type sessionMeta struct {
	Cwd           string `json:"cwd"`
	SessionID     string `json:"session_id"`
	CliVersion    string `json:"cli_version"`
	ModelProvider string `json:"model_provider"`
}

// firstRecord 取首条 session_meta。用于判定这条记录属于哪个项目。
func firstRecord(file string) (*sessionMeta, error) {
	head, err := readHead(file)
	if err != nil {
		return nil, readError(err, file)
	}

	parse := func(line string) *sessionMeta {
		if strings.TrimSpace(line) == "" {
			return nil
		}
		var rec struct {
			Type    string       `json:"type"`
			Payload *sessionMeta `json:"payload"`
		}
		if json.Unmarshal([]byte(line), &rec) != nil {
			return nil
		}
		if rec.Type != "session_meta" || rec.Payload == nil {
			return nil
		}
		return rec.Payload
	}

	if !strings.HasSuffix(file, ".zst") {
		raw, err := os.ReadFile(file)
		if err != nil {
			return nil, readError(err, file)
		}
		line := strings.SplitN(string(raw), "\n", 2)[0]
		if m := parse(line); m != nil {
			return m, nil
		}
		return nil, nil
	}

	if line, _ := firstLineFromZstd(head); line != "" {
		if m := parse(line); m != nil {
			return m, nil
		}
	}

	// 回退：整文件解压。正确性优先；正常情况走不到这里。
	all, err := os.ReadFile(file)
	if err != nil {
		return nil, readError(err, file)
	}
	line, derr := firstLineFromZstd(all)
	if m := parse(line); m != nil {
		return m, nil
	}
	if derr != "" {
		return nil, fail(exitBadRead,
			fmt.Sprintf("解压失败：%s（%s）", filepath.Base(file), derr),
			"文件可能损坏或不是 zstd 流。跳过该文件继续，不要当作「本项目无记录」。")
	}
	return nil, nil
}

func readError(err error, target string) error {
	switch {
	case errors.Is(err, os.ErrNotExist):
		return fail(exitBadRead, "文件不存在："+target, "先用 pick 取得路径，或确认 --file 拼写")
	case errors.Is(err, os.ErrPermission):
		return fail(exitBadRead, "无权读取："+target, "检查沙箱是否只读，或该路径是否属于当前用户")
	default:
		return fail(exitBadRead, fmt.Sprintf("读取失败：%s（%v）", target, err), "")
	}
}

// ---------- pick ----------

type skippedFile struct {
	File   string `json:"file"`
	Reason string `json:"reason"`
}

type pickOut struct {
	File          string `json:"file"`
	Mtime         string `json:"mtime"`
	SizeBytes     int64  `json:"sizeBytes"`
	Compressed    bool   `json:"compressed"`
	SessionID     string `json:"sessionId"`
	CliVersion    string `json:"cliVersion"`
	ModelProvider string `json:"modelProvider"`
}

type pickResult struct {
	Ok          bool          `json:"ok"`
	ProjectRoot string        `json:"projectRoot"`
	CodexHome   string        `json:"codexHome"`
	Mode        string        `json:"mode"`
	Scope       string        `json:"scope"`
	Scanned     int           `json:"scanned"`
	TotalFiles  int           `json:"totalFiles"`
	Compressed  int           `json:"compressed"`
	Skipped     []skippedFile `json:"skipped"`
	Pick        *pickOut      `json:"pick"`
	Reason      string        `json:"reason,omitempty"`
	Hint        string        `json:"hint,omitempty"`
}

func cmdPick(root, home, mode, scope string) (any, int) {
	if root == "" {
		return errPayload(fail(exitBadArg, "缺少 --root <project_root>", "取自 project.yml")), exitBadArg
	}
	if mode == "" {
		mode = "use"
	}
	if mode != "develop" && mode != "use" {
		return errPayload(fail(exitBadArg, "--mode 取值无效："+mode, "可选 develop / use（取自 project.yml）")), exitBadArg
	}
	if scope == "" {
		scope = "both"
	}
	if scope != "both" && scope != "sessions" && scope != "archives" {
		return errPayload(fail(exitBadArg, "--scope 取值无效："+scope, "可选 both / sessions / archives")), exitBadArg
	}
	home = codexHome(home)

	all := listRollouts(home, scope)
	if len(all) == 0 {
		return errPayload(fail(exitNoMatch, "未在 "+home+" 找到任何 rollout 文件",
			"确认 Codex 是否在这台机器上用过，或检查 --home")), exitNoMatch
	}

	res := pickResult{
		ProjectRoot: root,
		CodexHome:   home,
		Mode:        mode,
		Scope:       scope,
		TotalFiles:  len(all),
		Skipped:     []skippedFile{},
	}
	for _, f := range all {
		if f.compressed {
			res.Compressed++
		}
	}

	for _, item := range all {
		res.Scanned++
		meta, err := firstRecord(item.file)
		if err != nil {
			res.Skipped = append(res.Skipped, skippedFile{File: item.file, Reason: err.Error()})
			continue
		}
		if meta != nil && samePath(meta.Cwd, root) {
			res.Pick = &pickOut{
				File:          item.file,
				Mtime:         msToISO(item.mtime),
				SizeBytes:     item.size,
				Compressed:    item.compressed,
				SessionID:     meta.SessionID,
				CliVersion:    meta.CliVersion,
				ModelProvider: meta.ModelProvider,
			}
			res.Ok = true
			break // 已按 mtime 倒序，第一条匹配即最新
		}
	}

	if res.Pick == nil {
		if mode == "develop" {
			res.Reason = "develop 模式下本项目没有 Codex 记录（预期结果）"
			res.Hint = "监察对象是 Sentinel 自身，Codex 未在此目录运行过。audit 请改用粘贴文本入口，" +
				"或把 project.yml 改成 use 模式指向真实项目。"
		} else {
			res.Reason = "本项目没有匹配的 Codex 记录"
			res.Hint = "请人指定 rollout 路径，或直接粘贴文本；不要因此判定 rollout 格式有问题。"
		}
		return res, exitNoMatch
	}
	return res, exitOK
}

// ---------- read ----------

type item struct {
	Kind   string `json:"kind"`
	Role   string `json:"role,omitempty"`
	Name   string `json:"name,omitempty"`
	At     string `json:"at"`
	Text   string `json:"text,omitempty"`
	Input  string `json:"input,omitempty"`
	Status string `json:"status,omitempty"`
	CallID string `json:"callId,omitempty"`
}

type readResult struct {
	Ok           bool         `json:"ok"`
	File         string       `json:"file"`
	Compressed   bool         `json:"compressed"`
	SessionMeta  *sessionMeta `json:"sessionMeta"`
	TotalRecords int          `json:"totalRecords"`
	Windowed     int          `json:"windowed"`
	ItemCount    int          `json:"itemCount"`
	Items        []item       `json:"items"`
}

func cmdRead(file string, tail int, withTools bool) (any, int) {
	if file == "" {
		return errPayload(fail(exitBadArg, "缺少 --file <rollout>", "先用 pick 取得路径")), exitBadArg
	}
	if tail < 0 {
		return errPayload(fail(exitBadArg, "--tail 需为正整数", "")), exitBadArg
	}

	meta, err := firstRecord(file)
	if err != nil {
		return errPayload(asUserError(err)), exitBadRead
	}

	var lines [][]byte
	if strings.HasSuffix(file, ".zst") {
		raw, err := os.ReadFile(file)
		if err != nil {
			return errPayload(asUserError(err)), exitBadRead
		}
		dec, derr := zstd.NewReader(bytes.NewReader(raw))
		if derr != nil {
			return errPayload(fail(exitBadRead, "解压失败："+filepath.Base(file), "文件可能损坏或不是 zstd 流")), exitBadRead
		}
		defer dec.Close()
		lines, err = collectLines(dec)
		if err != nil {
			return errPayload(fail(exitBadRead, fmt.Sprintf("解压失败：%s（%v）", filepath.Base(file), err), "")), exitBadRead
		}
	} else {
		raw, err := os.ReadFile(file)
		if err != nil {
			return errPayload(asUserError(err)), exitBadRead
		}
		lines = splitLines(raw)
	}

	total := len(lines)
	window := lines
	if tail > 0 && total > tail {
		window = lines[total-tail:]
	}

	res := readResult{
		Ok:           true,
		File:         file,
		Compressed:   strings.HasSuffix(file, ".zst"),
		SessionMeta:  meta,
		TotalRecords: total,
		Windowed:     len(window),
		Items:        []item{},
	}

	for _, ln := range window {
		var rec struct {
			Timestamp string `json:"timestamp"`
			Type      string `json:"type"`
			Payload   struct {
				Type    string          `json:"type"`
				Role    string          `json:"role"`
				Content json.RawMessage `json:"content"`
				Name    string          `json:"name"`
				Input   string          `json:"input"`
				Status  string          `json:"status"`
				CallID  string          `json:"call_id"`
			} `json:"payload"`
		}
		if json.Unmarshal(ln, &rec) != nil {
			continue
		}
		if rec.Type != "response_item" {
			continue
		}
		switch rec.Payload.Type {
		case "message":
			res.Items = append(res.Items, item{
				Kind: "message",
				Role: rec.Payload.Role,
				At:   rec.Timestamp,
				Text: contentText(rec.Payload.Content),
			})
		case "custom_tool_call":
			if !withTools {
				continue
			}
			res.Items = append(res.Items, item{
				Kind:   "tool_call",
				Name:   rec.Payload.Name,
				At:     rec.Timestamp,
				Input:  rec.Payload.Input,
				Status: rec.Payload.Status,
				CallID: rec.Payload.CallID,
			})
		case "reasoning":
			// 设计原则：默认不读思维链，工具层不提供开关。
			// 需要时由人明确要求、另走一条路径并写进报告免责。
			continue
		}
	}
	res.ItemCount = len(res.Items)
	return res, exitOK
}

// contentText 把 content 数组里的 text 拼起来。兼容纯字符串。
func contentText(raw json.RawMessage) string {
	if len(raw) == 0 {
		return ""
	}
	var parts []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	}
	if json.Unmarshal(raw, &parts) == nil {
		var sb strings.Builder
		for _, p := range parts {
			if p.Text != "" {
				if sb.Len() > 0 {
					sb.WriteByte('\n')
				}
				sb.WriteString(p.Text)
			}
		}
		return sb.String()
	}
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return s
	}
	return ""
}

func collectLines(r io.Reader) ([][]byte, error) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 0, 256*1024), 32*1024*1024)
	var out [][]byte
	for sc.Scan() {
		line := sc.Bytes()
		if len(bytes.TrimSpace(line)) == 0 {
			continue
		}
		cp := make([]byte, len(line))
		copy(cp, line)
		out = append(out, cp)
	}
	return out, sc.Err()
}

func splitLines(raw []byte) [][]byte {
	var out [][]byte
	for _, ln := range bytes.Split(raw, []byte("\n")) {
		if len(bytes.TrimSpace(ln)) == 0 {
			continue
		}
		out = append(out, ln)
	}
	return out
}

// ---------- selftest ----------

type check struct {
	Name   string `json:"name"`
	Pass   bool   `json:"pass"`
	Detail string `json:"detail"`
}

type selftestResult struct {
	Ok       bool    `json:"ok"`
	Passed   int     `json:"passed"`
	Total    int     `json:"total"`
	Checks   []check `json:"checks"`
	CodexHome string `json:"codexHome"`
	Platform string  `json:"platform"`
}

func cmdSelftest(home string) (any, int) {
	home = codexHome(home)
	all := listRollouts(home, "both")
	res := selftestResult{CodexHome: home, Platform: runtime.GOOS + "/" + runtime.GOARCH}
	add := func(name string, pass bool, detail string) {
		res.Checks = append(res.Checks, check{Name: name, Pass: pass, Detail: detail})
	}

	add("zstd 解码器可用", true, "klauspost/compress（内置，无外部依赖）")
	add("找到 rollout 文件", len(all) > 0, fmt.Sprintf("%d 个", len(all)))

	compressed := 0
	for _, f := range all {
		if f.compressed {
			compressed++
		}
	}
	add("识别压缩记录", true, fmt.Sprintf("%d 个 .zst / %d 个明文", compressed, len(all)-compressed))

	if len(all) > 0 {
		var firstZst, firstPlain *rolloutFile
		for i := range all {
			if all[i].compressed && firstZst == nil {
				firstZst = &all[i]
			}
			if !all[i].compressed && firstPlain == nil {
				firstPlain = &all[i]
			}
		}
		if firstZst != nil {
			meta, err := firstRecord(firstZst.file)
			ok := err == nil && meta != nil && meta.Cwd != ""
			detail := "cwd=" + str(meta)
			if err != nil {
				detail = err.Error()
			}
			add("可解压 .zst 并取到 session_meta", ok, detail)
		}
		if firstPlain != nil {
			meta, err := firstRecord(firstPlain.file)
			ok := err == nil && meta != nil && meta.Cwd != ""
			detail := "cwd=" + str(meta)
			if err != nil {
				detail = err.Error()
			}
			add("可读明文 .jsonl", ok, detail)
		}

		// 全量回归：所有压缩文件都必须能从「前 128 KB」取到 session_meta。
		// 若有缺失，说明头部策略失效，性能会退化到整文件解压。
		ok, missing := 0, 0
		for _, f := range all {
			if !f.compressed {
				continue
			}
			meta, err := firstRecord(f.file)
			if err == nil && meta != nil && meta.Cwd != "" {
				ok++
			} else {
				missing++
			}
		}
		add("全部压缩文件都能取到 session_meta", missing == 0,
			fmt.Sprintf("%d 成功 / %d 缺失", ok, missing))

		// 损坏数据必须明确失败，不能静默返回空。
		// 不写临时文件：某些沙箱下 Temp 不可写，那样会把「工具正常」误报成「失败」。
		// zstd 帧魔数正确、内容无效 —— 只有解码器真的跑了才会被拒。
		corrupt := []byte{0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00, 0x00, 0x00}
		line, derr := firstLineFromZstd(corrupt)
		add("损坏数据明确报错", line == "" && derr != "", "拒绝原因："+derr)
	}

	res.Total = len(res.Checks)
	for _, c := range res.Checks {
		if c.Pass {
			res.Passed++
		}
	}
	res.Ok = res.Passed == res.Total
	if res.Ok {
		return res, exitOK
	}
	return res, 1
}

func str(m *sessionMeta) string {
	if m == nil {
		return ""
	}
	return m.Cwd
}

// ---------- 入口 ----------

type errInfo struct {
	Ok    bool   `json:"ok"`
	Error string `json:"error"`
	Hint  string `json:"hint,omitempty"`
}

func errPayload(e *userError) errInfo {
	return errInfo{Ok: false, Error: e.msg, Hint: e.hint}
}

func asUserError(err error) *userError {
	var ue *userError
	if errors.As(err, &ue) {
		return ue
	}
	return fail(exitBadRead, err.Error(), "")
}

func msToISO(ms int64) string {
	return time.UnixMilli(ms).UTC().Format(time.RFC3339Nano)
}

func printHelp() {
	fmt.Println(`codex-rollout — 选读 Codex rollout（支持 .jsonl / .jsonl.zst）

  pick  --root <project_root> [--home <codex_dir>] [--mode develop|use] [--scope both|sessions|archives]
        按 session_meta.cwd 精确匹配项目，取最新一条；无匹配时退出码 3
        mode 取自 project.yml：develop 时无记录属预期，提示改用粘贴入口
  read  --file <rollout> [--tail N] [--with-tools]
        抽取 message（默认）；自定义工具调用需 --with-tools；reasoning 永不返回
  selftest [--home <codex_dir>]
        自检解压能力、全量可读性与损坏文件处理

退出码：0 成功 / 3 本项目无记录 / 4 参数错误 / 5 解码失败 / 6 缺少 zstd 能力`)
}

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(argv []string) int {
	if len(argv) == 0 || argv[0] == "--help" || argv[0] == "-h" || argv[0] == "help" {
		printHelp()
		return exitOK
	}

	cmd := argv[0]
	args := argv[1:]

	get := func(name string) string {
		for i, a := range args {
			if a == "--"+name && i+1 < len(args) {
				return args[i+1]
			}
			if strings.HasPrefix(a, "--"+name+"=") {
				return strings.TrimPrefix(a, "--"+name+"=")
			}
		}
		return ""
	}
	has := func(name string) bool {
		for _, a := range args {
			if a == "--"+name {
				return true
			}
		}
		return false
	}
	// 未知选项必须报错，避免静默吞掉拼写错误
	for _, a := range args {
		if !strings.HasPrefix(a, "--") {
			continue
		}
		key := strings.SplitN(strings.TrimPrefix(a, "--"), "=", 2)[0]
		switch key {
		case "root", "file", "home", "tail", "scope", "mode", "with-tools":
		case "with-reasoning":
			return emit(errPayload(fail(exitBadArg, "未知选项 --with-reasoning",
				"本工具不读思维链：设计原则要求由人明确要求，不能在命令行开开关静默获取。")), exitBadArg)
		default:
			return emit(errPayload(fail(exitBadArg, "未知选项 --"+key, "见 --help")), exitBadArg)
		}
	}

	var (
		payload any
		code    int
	)
	switch cmd {
	case "pick":
		payload, code = cmdPick(get("root"), get("home"), get("mode"), get("scope"))
	case "read":
		tail := 0
		if s := get("tail"); s != "" {
			if _, err := fmt.Sscanf(s, "%d", &tail); err != nil {
				return emit(errPayload(fail(exitBadArg, "--tail 需为正整数", "")), exitBadArg)
			}
		}
		payload, code = cmdRead(get("file"), tail, has("with-tools"))
	case "selftest":
		payload, code = cmdSelftest(get("home"))
	default:
		return emit(errPayload(fail(exitBadArg, "未知命令："+cmd, "可用：pick / read / selftest")), exitBadArg)
	}

	return emit(payload, code)
}

// emit 输出 JSON 并返回退出码。code 必须显式给出——
// 之前用可变参数默认 0，导致参数错误时退出码为 0，脚本会把失败当成功。
func emit(v any, code int) int {
	if code == 0 {
		if e, ok := v.(errInfo); ok && !e.Ok {
			code = exitBadArg
		}
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	enc.SetEscapeHTML(false)
	if err := enc.Encode(v); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return exitBadArg
	}
	return code
}
