#!/usr/bin/env bash
set -euo pipefail

cd /home/rolf/proj/artigos
mkdir -p logs

/usr/bin/flock -n /tmp/openalex.lock /usr/bin/Rscript consulta_oa.r >> logs/openalex.log 2>&1

