#!/usr/bin/env bash
# CcLint installer
# Usage: curl -fsSL https://raw.githubusercontent.com/seunggabi/cclint/main/install.sh | bash

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_info()  { echo -e "${GREEN}$1${NC}"; }
print_warn()  { echo -e "${YELLOW}$1${NC}"; }
print_error() { echo -e "${RED}$1${NC}"; }

# Node.js 확인
if ! command -v node &>/dev/null; then
  print_error "Node.js가 필요합니다. https://nodejs.org 에서 설치하세요."
  exit 1
fi

NODE_MAJOR=$(node -e "process.stdout.write(process.version.slice(1).split('.')[0])")
if [ "$NODE_MAJOR" -lt 18 ]; then
  print_error "Node.js 18 이상이 필요합니다. 현재: $(node --version)"
  exit 1
fi

print_info "CcLint 설치 중..."

npm install -g @seunggabi/cclint

print_info "✅ CcLint 설치 완료!"
echo ""
echo "사용법:"
echo '  cclint "커밋 메시지 잘 작성해줘"'
echo '  cclint --fix "테스트 코드 작성해줘"'
echo "  cclint .                           # 현재 디렉토리 .md 파일 lint"
echo ""
echo "자세한 내용: https://github.com/seunggabi/cclint"

# gh 를 백그라운드로 실행하고 15초 안에 끝나지 않으면 종료한다 (macOS 에는 timeout 명령이 없음)
# $1: stderr 를 담을 파일, 나머지: gh 인자. stdout 은 버리고, stdin 은 닫아
# curl | bash 에서 gh 가 스크립트 입력을 읽지 않게 한다.
# Ctrl-C(STAR_INT)가 감지되면 즉시 gh 를 종료하고 돌아온다.
gh_guarded() {
  local errfile="$1" pid i=0 rc=0
  shift
  gh "$@" >/dev/null 2>"$errfile" </dev/null &
  pid=$!
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 75 ] && [ -z "$STAR_INT" ]; do
    sleep 0.2
    i=$((i + 1))
  done
  kill -0 "$pid" 2>/dev/null && kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null || rc=$?
  return "$rc"
}

# GitHub 별 요청 (설치당 한 번, 선택 사항)
# 끄기: CCLINT_NO_STAR=1. 이 과정은 설치 결과(종료 코드)에 영향을 주지 않는다.
offer_star() {
  local repo="seunggabi/cclint"
  local url="https://github.com/$repo"
  local marker="${XDG_CONFIG_HOME:-$HOME/.config}/cclint/star-offered"
  local ans="" errfile="" rc=0 out=""
  STAR_INT=""

  # 입력과 출력이 모두 터미널일 때만, CI/root 가 아닐 때만 묻는다
  [ -n "${CCLINT_NO_STAR:-}" ] && return 0
  [ -n "${CI:-}" ] && return 0
  [ "$(id -u 2>/dev/null)" = "0" ] && return 0
  [ -t 1 ] || return 0
  [ -e "$marker" ] && return 0
  # curl | bash 로 실행하면 stdin이 스크립트이므로 /dev/tty 에서 답을 읽는다
  if [ ! -t 0 ] && ! ( : </dev/tty ) 2>/dev/null; then
    return 0
  fi

  # 기록할 수 없으면 매번 묻게 되므로 조용히 건너뛴다
  { mkdir -p "$(dirname "$marker")" && : > "$marker"; } 2>/dev/null || return 0

  if ! command -v gh &>/dev/null; then
    print_info "CcLint가 도움이 되셨다면 GitHub에서 별을 눌러 주세요: $url"
    return 0
  fi

  errfile=$(mktemp 2>/dev/null) || errfile=""
  if [ -z "$errfile" ]; then
    print_info "CcLint가 도움이 되셨다면 GitHub에서 별을 눌러 주세요: $url"
    return 0
  fi

  # Ctrl-C 는 "아니오"로 처리하고 설치 결과에는 영향을 주지 않는다
  trap 'STAR_INT=1' INT
  gh_guarded "$errfile" api --hostname github.com "user/starred/$repo"
  rc=$?
  if [ -n "$STAR_INT" ]; then
    rm -f "$errfile"
    trap - INT
    echo ""
    return 0
  fi
  if [ "$rc" -eq 0 ]; then
    rm -f "$errfile"
    trap - INT
    return 0
  fi
  if ! grep -q "HTTP 404" "$errfile" 2>/dev/null; then
    rm -f "$errfile"
    trap - INT
    print_info "CcLint가 도움이 되셨다면 GitHub에서 별을 눌러 주세요: $url"
    return 0
  fi
  rm -f "$errfile"

  # 별을 아직 누르지 않은 경우: 한 번만 묻고, 기본값은 "아니오" (30초 안에 답이 없어도 "아니오")
  # read 는 명령 치환 안에서 실행한다: 거기서는 Ctrl-C 가 read 를 바로 끝낸다
  if [ -t 0 ]; then
    out="/dev/stdout"
    printf '%s' "CcLint가 마음에 드셨나요? GitHub에서 별을 눌러 드릴까요? [y/N] " >"$out"
    ans=$(read -r -t "${CCLINT_STAR_TIMEOUT:-30}" a && printf '%s' "$a") || ans=""
  else
    out="/dev/tty"
    printf '%s' "CcLint가 마음에 드셨나요? GitHub에서 별을 눌러 드릴까요? [y/N] " >"$out"
    ans=$(read -r -t "${CCLINT_STAR_TIMEOUT:-30}" a </dev/tty && printf '%s' "$a") || ans=""
  fi
  [ -n "$STAR_INT" ] && ans=""
  [ -z "$ans" ] && echo "" >"$out"

  case "$ans" in
    [yY]*)
      gh_guarded /dev/null api --hostname github.com -X PUT "user/starred/$repo"
      rc=$?
      if [ -n "$STAR_INT" ]; then
        echo ""
      elif [ "$rc" -eq 0 ]; then
        print_info "⭐ 별을 눌러 주셔서 감사합니다!"
      else
        print_info "별을 누르지 못했습니다. 괜찮으시면 직접 눌러 주세요: $url"
      fi
      ;;
  esac
  trap - INT
  return 0
}

( set +e; offer_star ) || true
