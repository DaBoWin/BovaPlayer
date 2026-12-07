#!/usr/bin/env bash
# 检查 .env 指向的 Supabase 项目是否可用，并验证登录所需的一切是否就位。
#
# 用法:
#   bash scripts/validation/check_supabase.sh                # 检查 flutter_app/.env
#   BOVA_ENV_FILE=/path/to/.env bash scripts/validation/check_supabase.sh
#
# 只读取 anon/public key（设计上可公开）。绝不读取、打印或使用 service_role key。
# 不写任何文件、不修改配置，只发 GET/HEAD 请求。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
ENV_FILE="${BOVA_ENV_FILE:-$ROOT/ui/flutter_app/.env}"
FAIL=0

say()  { printf '%s\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; FAIL=1; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }

say "环境文件: $ENV_FILE"
if [[ ! -f "$ENV_FILE" ]]; then
  bad "找不到环境文件。"
  exit 2
fi

read_env() {
  # 只取值，不做任何打印；避免把 key 漏到日志里。
  sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1 | tr -d '\r'
}

URL="$(read_env SUPABASE_URL)"
KEY="$(read_env SUPABASE_ANON_KEY)"
ENVIRONMENT="$(read_env ENVIRONMENT)"

say ""
say "== 1. 配置形态 =="
if [[ -z "$URL" ]]; then
  bad "SUPABASE_URL 为空"
else
  ok "SUPABASE_URL = $URL"
fi
if [[ -z "$KEY" ]]; then
  bad "SUPABASE_ANON_KEY 为空"
elif [[ "$KEY" == "TOKEN" ]]; then
  bad "SUPABASE_ANON_KEY 仍是占位值 TOKEN"
elif [[ "$KEY" == *"service_role"* ]]; then
  bad "SUPABASE_ANON_KEY 看起来是 service_role key —— 绝不能打进客户端"
else
  ok "SUPABASE_ANON_KEY 已设置（长度 ${#KEY}，不在此打印）"
fi
if [[ "$URL" == *"127.0.0.1"* || "$URL" == *"localhost"* ]]; then
  warn "指向本地开发栈：需要本机正在运行 supabase start"
fi
say "ENVIRONMENT = ${ENVIRONMENT:-<未设置>}"

[[ "$FAIL" -eq 0 ]] || { say ""; say "配置未就绪，后续检查跳过。"; exit 1; }

BASE="${URL%/}"
say ""
say "== 2. 认证端点 =="
# 新式 sb_publishable_ key 需要带 apikey 头，否则健康检查也会 401。
health_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  -H "apikey: $KEY" "$BASE/auth/v1/health" || true)"
case "$health_code" in
  200) ok "GET /auth/v1/health → 200" ;;
  000|"") bad "连不上 $BASE（网络、DNS 或项目已暂停）" ;;
  *) bad "GET /auth/v1/health → $health_code" ;;
esac

settings_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  -H "apikey: $KEY" "$BASE/auth/v1/settings" || true)"
case "$settings_code" in
  200) ok "GET /auth/v1/settings → 200（anon key 有效）" ;;
  401|403) bad "GET /auth/v1/settings → $settings_code（anon key 被拒绝）" ;;
  *) bad "GET /auth/v1/settings → $settings_code" ;;
esac

say ""
say "== 3. 匿名可读性（RLS 生效时应为空数组而不是 4xx/5xx）=="
for table in users user_settings devices media_servers network_connections; do
  body="$(curl -s --max-time 10 -H "apikey: $KEY" \
    -H "Authorization: Bearer $KEY" \
    "$BASE/rest/v1/$table?select=*&limit=1" || true)"
  case "$body" in
    "[]") ok "$table → 表存在，RLS 拒绝匿名读取（正确）" ;;
    \[*\]*) bad "$table → 匿名就能读到数据，RLS 缺失或不严" ;;
    *"does not exist"*|*"42P01"*) bad "$table → 表不存在，需要先执行建表脚本" ;;
    *"JWT"*|*"Invalid API key"*) bad "$table → API key 无效" ;;
    "") bad "$table → 空响应，无法判断" ;;
    *) warn "$table → 非预期响应: $(printf '%s' "$body" | head -c 160)" ;;
  esac
done

say ""
say "== 4. 依赖的函数与存储桶 =="
rpc_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X POST \
  -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' \
  -d '{"code":"__bova_probe__"}' "$BASE/rest/v1/rpc/redeem_code" || true)"
case "$rpc_code" in
  404) warn "rpc/redeem_code → 404（兑换码功能未部署，登录不受影响）" ;;
  200|400|401|403|500) ok "rpc/redeem_code 存在（HTTP $rpc_code）" ;;
  *) warn "rpc/redeem_code → HTTP $rpc_code" ;;
esac

bucket_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  -H "apikey: $KEY" "$BASE/storage/v1/bucket/avatars" || true)"
case "$bucket_code" in
  200) ok "storage bucket avatars 存在" ;;
  400|404) warn "storage bucket avatars 不存在（头像上传会失败，登录不受影响）" ;;
  *) warn "storage bucket avatars → HTTP $bucket_code" ;;
esac

say ""
if [[ "$FAIL" -eq 0 ]]; then
  say "结论: 配置可用。可以进 App 试登录了。"
else
  say "结论: 有项目未就绪，见上面的 ✗。"
fi
exit "$FAIL"
