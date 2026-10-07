#!/bin/sh
# OpenClaw runs in Docker container "openclaw" . Host original: openclaw.host
if [ -t 0 ] && [ -t 1 ]; then
  T=-it
  # neon lobster splash, once per container start (interactive terminals only)
  S=$(docker inspect -f '{{.State.StartedAt}}' openclaw 2>/dev/null)
  STAMP="${XDG_CACHE_HOME:-$HOME/.cache}/openclaw-splash-stamp"
  if [ -n "$S" ] && [ "$(cat "$STAMP" 2>/dev/null)" != "$S" ] && [ -z "$NO_COLOR" ] && [ -z "$OPENCLAW_HIDE_BANNER" ]; then
    mkdir -p "$(dirname "$STAMP")"; printf '%s' "$S" > "$STAMP"
    R='\033[1;38;5;199m'; C='\033[1;38;5;51m'; G='\033[1;38;5;46m'; D='\033[2;38;5;244m'; X='\033[0m'
    printf "${R}      (\\\\/)       (\\\\/)${X}\n"
    printf "${R}       \\\\_\\\\  ___  /_/${X}\n"
    printf "${C}     .-\"\"\"\"( ${G}o${C} . ${G}o${C} )\"\"\"\".-${X}\n"
    printf "${C}    /  /\\\\_/|  ___  |\\\\_/\\\\  \\\\${X}\n"
    printf "${R}   <__/   /_|_/   \\\\_|_\\\\   \\\\__>${X}\n"
    printf "${C}   ╔═╗╔═╗╔═╗╔╗╔╔═╗╦  ╔═╗╦ ╦${X}\n"
    printf "${C}   ║ ║╠═╝║╣ ║║║║  ║  ╠═╣║║║${X}\n"
    printf "${C}   ╚═╝╩  ╚═╝╝╚╝╚═╝╩═╝╩ ╩╚╩╝${X}\n"
    printf "${D}   containerized · egress-fenced · local ollama${X}\n\n"
  fi
else T=-i; fi
exec docker exec $T openclaw openclaw "$@"
