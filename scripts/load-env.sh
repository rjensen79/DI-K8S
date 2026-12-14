#!/usr/bin/env bash
# Source this file to load .env. It reads KEY=VALUE lines literally.
# The shell does not expand $, backticks, or quotes inside values, so passwords with $ work.
# One pair of surrounding single or double quotes is removed. Lines starting with # are ignored.
if [ -n "${1:-}" ]; then _di_env="$1"
elif [ -n "${BASH_SOURCE[0]:-}" ]; then _di_env="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.env"
else _di_env="$PWD/.env"   # zsh and other shells: run from the repo root
fi
if [ -f "$_di_env" ]; then
  while IFS= read -r _line || [ -n "$_line" ]; do
    case "$_line" in ''|'#'*) continue ;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    case "$_k" in *[!A-Za-z0-9_]*|'') continue ;; esac
    case "$_v" in
      \'*\') _v="${_v:1:${#_v}-2}" ;;
      \"*\") _v="${_v:1:${#_v}-2}" ;;
    esac
    export "$_k=$_v"
  done < "$_di_env"
fi
unset _di_env _line _k _v
