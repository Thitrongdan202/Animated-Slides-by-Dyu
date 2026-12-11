#!/usr/bin/env bash
# MorphSlides Studio - Bash Interactive Downloader (macOS / Linux)
# Usage: curl -fsSL https://raw.githubusercontent.com/Thitrongdan202/Animated-Slides-by-Dyu/main/download.sh | bash

set -u

DEFAULT_MANIFEST_URL="https://raw.githubusercontent.com/Thitrongdan202/Animated-Slides-by-Dyu/main/manifest.json"
DEST_ROOT="${PPT_DEST_DIR:-$(pwd)/Powerpoint-Templates}"

if ! command -v curl >/dev/null 2>&1; then
    echo "Lỗi: Không tìm thấy lệnh 'curl'. Vui lòng cài đặt curl trước khi chạy." >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "Lỗi: Không tìm thấy 'python3'. Vui lòng cài đặt Python 3 để đọc manifest.json." >&2
    exit 1
fi

WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/ppt_dl.XXXXXX")"
MANIFEST_FILE="$WORK_TMP/manifest.json"

cleanup() {
    rm -rf "$WORK_TMP"
}
trap cleanup EXIT

if [ -n "${PPT_MANIFEST_LOCAL:-}" ] && [ -f "$PPT_MANIFEST_LOCAL" ]; then
    cp "$PPT_MANIFEST_LOCAL" "$MANIFEST_FILE"
else
    echo "Đang tải danh mục từ kho lưu trữ..."
    if ! curl -fsSL "$DEFAULT_MANIFEST_URL" -o "$MANIFEST_FILE"; then
        echo "Lỗi: Không thể tải manifest.json từ $DEFAULT_MANIFEST_URL" >&2
        exit 1
    fi
fi

# Open tty descriptor for interactive prompts when piped via curl | bash
if [ -t 0 ]; then
    exec 3<&0
elif [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null; then
    exec 3</dev/tty
else
    exec 3<&0
fi

read_prompt() {
    local prompt_text="$1"
    printf "%s" "$prompt_text"
    IFS= read -r REPLY <&3 || return 1
    REPLY="${REPLY#"${REPLY%%[![:space:]]*}"}"
    REPLY="${REPLY%"${REPLY##*[![:space:]]}"}"
    return 0
}

py_manifest() {
    python3 - "$MANIFEST_FILE" "$@" <<'PYEOF'
import json
import sys
import urllib.parse

manifest_path = sys.argv[1]
mode = sys.argv[2]

with open(manifest_path, "r", encoding="utf-8") as fh:
    data = json.load(fh)

repo = data.get("repo") or "Thitrongdan202/Animated-Slides-by-Dyu"
branch = data.get("branch") or "main"
cats = data.get("categories", [])

def fmt_size(kb):
    if kb >= 1024:
        return f"{kb / 1024:.1f} MB"
    return f"{kb} KB"

def url_encode_path(rel):
    return "/".join(urllib.parse.quote(seg, safe="") for seg in rel.lstrip("/").split("/"))

if mode == "meta":
    total_all = sum(len(c.get("items", [])) for c in cats)
    print(f"{repo}\t{branch}\t{len(cats)}\t{total_all}")
elif mode == "cats":
    for idx, c in enumerate(cats, 1):
        print(f"{idx}\t{c['slug']}\t{c['name']}\t{len(c.get('items', []))}")
elif mode == "items":
    cat_idx = int(sys.argv[3]) - 1
    c = cats[cat_idx]
    for idx, it in enumerate(c.get("items", []), 1):
        sub = it.get("subgroup") or ""
        print(f"{idx}\t{sub}\t{it['name']}\t{fmt_size(int(it.get('size_kb', 0)))}")
elif mode == "queue_all":
    for c in cats:
        for it in c.get("items", []):
            url = f"https://raw.githubusercontent.com/{repo}/{branch}/{url_encode_path(it['template_path'])}"
            print(f"{c['slug']}\t{it['filename']}\t{fmt_size(int(it.get('size_kb', 0)))}\t{url}")
elif mode == "queue_cat":
    cat_idx = int(sys.argv[3]) - 1
    c = cats[cat_idx]
    for it in c.get("items", []):
        url = f"https://raw.githubusercontent.com/{repo}/{branch}/{url_encode_path(it['template_path'])}"
        print(f"{c['slug']}\t{it['filename']}\t{fmt_size(int(it.get('size_kb', 0)))}\t{url}")
elif mode == "queue_select":
    cat_idx = int(sys.argv[3]) - 1
    sel_raw = sys.argv[4]
    c = cats[cat_idx]
    items = c.get("items", [])
    seen = set()
    for tok in [t.strip() for t in sel_raw.split(",") if t.strip()]:
        if not tok.isdigit():
            sys.exit(2)
        num = int(tok)
        if num < 1 or num > len(items):
            sys.exit(2)
        if num not in seen:
            seen.add(num)
            it = items[num - 1]
            url = f"https://raw.githubusercontent.com/{repo}/{branch}/{url_encode_path(it['template_path'])}"
            print(f"{c['slug']}\t{it['filename']}\t{fmt_size(int(it.get('size_kb', 0)))}\t{url}")
PYEOF
}

download_queue() {
    local queue_text="$1"
    local total
    total="$(printf "%s\n" "$queue_text" | grep -c . || true)"
    if [ "$total" -eq 0 ]; then
        echo "Không có mẫu nào được chọn."
        return
    fi

    local i=0 ok=0 fail=0 touched_file="$WORK_TMP/touched_dirs.txt"
    : > "$touched_file"
    echo ""
    while IFS=$'\t' read -r cat_slug filename size_str url; do
        [ -n "$filename" ] || continue
        i=$((i + 1))
        local dest_dir="$DEST_ROOT/$cat_slug"
        mkdir -p "$dest_dir"
        printf "%s\n" "$dest_dir" >> "$touched_file"
        local dest_file="$dest_dir/$filename"
        printf "[%d/%d] Đang tải %s (%s) ... " "$i" "$total" "$filename" "$size_str"
        if curl -fsSL --create-dirs -o "$dest_file" "$url"; then
            echo "Xong"
            ok=$((ok + 1))
        else
            echo "Lỗi tải tệp"
            fail=$((fail + 1))
        fi
    done <<EOF
$queue_text
EOF

    echo ""
    echo "Hoàn tất: $ok/$total tệp tải thành công."
    if [ "$fail" -gt 0 ]; then
        echo "Thất bại: $fail tệp."
    fi
    sort -u "$touched_file" | while IFS= read -r dir_path; do
        [ -n "$dir_path" ] && echo "Thư mục lưu: $dir_path"
    done
    echo ""
}

IFS=$'\t' read -r REPO_SLUG BRANCH_NAME CAT_COUNT TOTAL_ALL <<EOF
$(py_manifest meta)
EOF

if [ "$CAT_COUNT" -eq 0 ]; then
    echo "Danh mục trống."
    exit 0
fi

while true; do
    echo ""
    echo "============================================================"
    echo "  POWERPOINT TEMPLATE COLLECTION - CHỌN DANH MỤC TẢI VỀ"
    echo "  Repo: $REPO_SLUG (nhánh: $BRANCH_NAME)"
    echo "============================================================"
    while IFS=$'\t' read -r c_idx c_slug c_name c_count; do
        printf "  [%2s] %s (%s mẫu)\n" "$c_idx" "$c_name" "$c_count"
    done <<EOF
$(py_manifest cats)
EOF
    echo "------------------------------------------------------------"
    echo "  [A]  Tải toàn bộ kho template ($TOTAL_ALL mẫu)"
    echo "  [0]  Thoát"
    echo ""

    read_prompt "Nhập lựa chọn danh mục (1-$CAT_COUNT, A, 0): " || break
    choice="$REPLY"
    [ "$choice" = "0" ] && { echo "Đã thoát trình tải template."; break; }

    choice_upper="$(printf "%s" "$choice" | tr '[:lower:]' '[:upper:]')"
    if [ "$choice_upper" = "A" ]; then
        q="$(py_manifest queue_all)"
        download_queue "$q"
        continue
    fi

    if ! printf "%s" "$choice" | grep -Eq '^[0-9]+$' || [ "$choice" -lt 1 ] || [ "$choice" -gt "$CAT_COUNT" ]; then
        echo "Lựa chọn không hợp lệ. Vui lòng thử lại."
        continue
    fi

    cat_num="$choice"
    cat_line="$(py_manifest cats | awk -F'\t' -v n="$cat_num" '$1==n {print; exit}')"
    IFS=$'\t' read -r _ c_slug c_name c_count <<EOF
$cat_line
EOF

    while true; do
        echo ""
        echo "--- Danh mục: $c_name ($c_count mẫu) ---"
        while IFS=$'\t' read -r i_idx i_sub i_name i_size; do
            if [ -n "$i_sub" ]; then
                printf "  [%2s] [%s] %s (%s)\n" "$i_idx" "$i_sub" "$i_name" "$i_size"
            else
                printf "  [%2s] %s (%s)\n" "$i_idx" "$i_name" "$i_size"
            fi
        done <<EOF
$(py_manifest items "$cat_num")
EOF
        echo "------------------------------------------------------------"
        echo "  Nhập số (ví dụ: 1 hoặc 1,3,5) | [A] Tải tất cả mục này | [B] Quay lại | [0] Thoát"

        read_prompt "Lựa chọn của bạn: " || exit 0
        sub_choice="$REPLY"
        sub_upper="$(printf "%s" "$sub_choice" | tr '[:lower:]' '[:upper:]')"

        if [ "$sub_upper" = "0" ]; then
            echo "Đã thoát trình tải template."
            exit 0
        elif [ "$sub_upper" = "B" ]; then
            break
        elif [ "$sub_upper" = "A" ]; then
            q="$(py_manifest queue_cat "$cat_num")"
            download_queue "$q"
            continue
        fi

        if ! q="$(py_manifest queue_select "$cat_num" "$sub_choice" 2>/dev/null)" || [ -z "$q" ]; then
            echo "Giá trị nhập không hợp lệ. Hãy nhập số từ 1-$c_count, cách nhau bởi dấu phay."
            continue
        fi
        download_queue "$q"
    done
done
