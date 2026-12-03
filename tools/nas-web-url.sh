#!/bin/sh
# 지금 쓰이는 임시 외부 주소 출력 (nas-tunnel 서비스가 재시작될 때마다 바뀜)
# 1순위: cloudflared 메트릭(/quicktunnel) — 로그가 지워져도 됨. 2순위: journal.
for p in 20241 20242 20243 20244 20245; do
  h=$(curl -s -m2 "http://127.0.0.1:$p/quicktunnel" 2>/dev/null | grep -o '[a-z0-9-]*\.trycloudflare\.com')
  [ -n "$h" ] && { echo "https://$h"; exit 0; }
done
journalctl -u nas-tunnel --no-pager -o cat 2>/dev/null | grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' | tail -1
