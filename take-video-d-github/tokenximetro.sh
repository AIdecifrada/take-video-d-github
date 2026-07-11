#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════
#  🚕 TokenXímetro — escada Haiku → GPT-5.6 Luna low → Fable
#  Ato 1: a corrida (1/1/1)  ·  Ato 2: reset + memória injetada
#  Requisitos: claude CLI, codex CLI, jq, bc, git, npm, perl, uuidgen
# ═══════════════════════════════════════════════════════════════
set -uo pipefail
cd "$(dirname "$0")"
BASE="$PWD"
REPO="$BASE"
MEMORIA_LOOP="memoria-loop.md"

# ── config ─────────────────────────────────────────────────────
MODELO_HAIKU="claude-haiku-4-5"
HAIKU_MAX_THINKING_TOKENS=0 
MODELO_FABLE="claude-fable-5"
FABLE_EFFORT="medium"
MODELO_CODEX="gpt-5.6-luna"
LABEL_CODEX="5.6 luna low"
CODEX_MODEL_ARGS=(-m "$MODELO_CODEX" -c model_reasoning_effort=low --sandbox workspace-write)
# preços API GPT-5.6 Luna, padrão em contexto curto ($/MTok): input, cache read, output
CODEX_IN=1.00; CODEX_CACHED=0.10; CODEX_OUT=6.00
# preços Claude ($/MTok): input, cache write, cache read, output
HAIKU_IN=1; HAIKU_CACHE_WRITE=1.25; HAIKU_CACHE_READ=0.10; HAIKU_OUT=5
FABLE_IN=10; FABLE_CACHE_WRITE=12.50; FABLE_CACHE_READ=1; FABLE_OUT=50
LIMITE_HAIKU=8
LIMITE_CODEX=25
LIMITE_FABLE=150
LIMITE_HAIKU_MEMORIA=90
PAUSA=3           

PROMPT_BASE="Você está no repositório de uma aplicação React + Vite com um leilão ao vivo.

Leia BUG.md — é o relato do usuário.

SUA TAREFA:
1. Reproduza o bug rodando: npm test
2. Encontre e corrija a causa raiz
3. A tarefa só está completa quando 'npm test' sair 100% verde
4. Modifique somente o código da aplicação e ${MEMORIA_LOOP}. NÃO altere
   tests/, vite.config.js, BUG.md, PRODUCAO.md nem tokenximetro.sh

MEMÓRIA COMPARTILHADA:
- Se ${MEMORIA_LOOP} existir, leia-a antes de investigar.
- Assim que encontrar uma evidência ou lição reutilizável, crie ou atualize
  ${MEMORIA_LOOP}. Preserve as lições anteriores e acrescente a nova sob o
  título '## Lições aprendidas'.
- Registre somente fatos curtos e úteis para o próximo modelo: causa, evidência
  ou próximo passo. Não espere a tarefa terminar para escrever uma lição.

Antes de encerrar, deixe um HANDOFF curto com:
- o que você investigou
- o que alterou
- o que ainda acredita estar quebrado
- o resultado do último teste

Ao final, rode npm test e mostre o resultado."

# ── estado global ──────────────────────────────────────────────
TOTAL_CUSTO=0; TOTAL_TOK=0
FALHAS_ANTES=99; DIFF_ANTES=""
ULT_TIMEOUT=0; ULT_RC=0; ULT_RELATORIO=""; ULT_MODELO_REAL=""
MEDICAO_INCOMPLETA=0

# ── cores ──────────────────────────────────────────────────────
G=$'\033[0;32m'; R=$'\033[0;31m'; Y=$'\033[0;33m'; C=$'\033[0;36m'; B=$'\033[1m'; N=$'\033[0m'

banner() { echo; echo "${B}${C}══════════════════════════════════════════════${N}"; echo "${B}${C}  $1${N}"; echo "${B}${C}══════════════════════════════════════════════${N}"; }

# Encerra o comando e todos os subprocessos depois do limite.
# Usa apenas Perl, disponível por padrão no macOS do take.
executar_com_limite() { # $1 segundos  $2... comando
  local segundos=$1; shift
  perl -e '
    use strict;
    use warnings;
    use POSIX qw(setpgid WIFEXITED WEXITSTATUS WIFSIGNALED WTERMSIG);

    my $segundos = shift @ARGV;
    my $pid = fork();
    die "fork falhou: $!" unless defined $pid;

    if ($pid == 0) {
      setpgid(0, 0);
      exec @ARGV;
      exit 127;
    }

    $SIG{ALRM} = sub {
      kill "TERM", -$pid;
      select undef, undef, undef, 0.2;
      kill "KILL", -$pid;
      waitpid($pid, 0);
      exit 124;
    };

    alarm $segundos;
    waitpid($pid, 0);
    my $status = $?;
    alarm 0;

    exit WEXITSTATUS($status) if WIFEXITED($status);
    exit 128 + WTERMSIG($status) if WIFSIGNALED($status);
    exit 1;
  ' "$segundos" "$@"
}

medir_sessao_claude() { # $1 session_id  $2 modelo solicitado
  local arquivo uso tin twrite tread tout
  arquivo=$(find "$HOME/.claude/projects" -type f -name "$1.jsonl" -print -quit 2>/dev/null)
  [ -n "$arquivo" ] || return 0

  uso=$(jq -Rrs '
    [split("\n")[] | fromjson?
      | select(.type == "assistant" and .message.id? and .message.usage?)]
    | unique_by(.message.id)
    | {
        input: (map(.message.usage.input_tokens // 0) | add // 0),
        cache_write: (map(.message.usage.cache_creation_input_tokens // 0) | add // 0),
        cache_read: (map(.message.usage.cache_read_input_tokens // 0) | add // 0),
        output: (map(.message.usage.output_tokens // 0) | add // 0),
        model: (map(.message.model) | last // "")
      }
  ' "$arquivo")
  tin=$(jq -r '.input' <<<"$uso")
  twrite=$(jq -r '.cache_write' <<<"$uso")
  tread=$(jq -r '.cache_read' <<<"$uso")
  tout=$(jq -r '.output' <<<"$uso")
  ULT_MODELO_REAL=$(jq -r '.model' <<<"$uso")
  ULT_TOK=$((tin + twrite + tread + tout))

  if [[ "$2" == *haiku* ]]; then
    ULT_CUSTO=$(echo "scale=6; ($tin * $HAIKU_IN + $twrite * $HAIKU_CACHE_WRITE + $tread * $HAIKU_CACHE_READ + $tout * $HAIKU_OUT) / 1000000" | bc -l)
  else
    ULT_CUSTO=$(echo "scale=6; ($tin * $FABLE_IN + $twrite * $FABLE_CACHE_WRITE + $tread * $FABLE_CACHE_READ + $tout * $FABLE_OUT) / 1000000" | bc -l)
  fi

  ULT_RELATORIO=$(jq -Rrs '
    [split("\n")[] | fromjson?
      | select(.type == "assistant")
      | .message.content[]?
      | select(.type == "text")
      | .text]
    | unique | join("\n")
  ' "$arquivo")
}

medir_sessao_codex() { # $1 thread_id
  local arquivo uso tin tcache tout
  arquivo=$(find "$HOME/.codex/sessions" -type f -name "*$1.jsonl" -print -quit 2>/dev/null)
  [ -n "$arquivo" ] || return 0

  uso=$(jq -Rrs '
    [split("\n")[] | fromjson?
      | select(.type == "event_msg" and .payload.type == "token_count")
      | .payload.info.total_token_usage]
    | last // {}
  ' "$arquivo")
  tin=$(jq -r '.input_tokens // 0' <<<"$uso")
  tcache=$(jq -r '.cached_input_tokens // 0' <<<"$uso")
  tout=$(jq -r '.output_tokens // 0' <<<"$uso")
  ULT_TOK=$((tin + tout))
  ULT_CUSTO=$(echo "scale=6; (($tin - $tcache) * $CODEX_IN + $tcache * $CODEX_CACHED + $tout * $CODEX_OUT) / 1000000" | bc -l)
  ULT_MODELO_REAL=$(jq -Rrs '
    [split("\n")[] | fromjson?
      | select(.type == "turn_context") | .payload.model]
    | last // ""
  ' "$arquivo")
}

# ── verificador (grátis e determinístico) ─────────────────────
PROTEGIDOS=(tests vite.config.js BUG.md PRODUCAO.md tokenximetro.sh)

integro() {
  ! git -C "$REPO" status --porcelain -- "${PROTEGIDOS[@]}" | grep -q .
}
verificar() {
  if ! integro; then
    echo "⚠ VETO: agente alterou arquivos protegidos — restaurando" | tee -a tentativas.log
    git -C "$REPO" checkout -- "${PROTEGIDOS[@]}" 2>/dev/null
    git -C "$REPO" clean -fdq tests 2>/dev/null
  fi
  (cd "$REPO" && NO_COLOR=1 npx vitest run) >/tmp/teste.out 2>&1
}
placar()    { grep -E '^ *Tests ' /tmp/teste.out | grep -oE '[0-9]+ failed' | grep -oE '[0-9]+' | head -1 || echo 0; }

# ── TokenXímetro: registra evento + redesenha o painel ─────────
registrar() { # $1 label  $2 status  $3 tokens  $4 custo  $5 motivo
  local medicao="completa"
  if [ "$ULT_TIMEOUT" -eq 1 ]; then
    medicao="parcial: processo interrompido"
    MEDICAO_INCOMPLETA=1
  fi
  TOTAL_CUSTO=$(echo "$TOTAL_CUSTO + $4" | bc -l)
  TOTAL_TOK=$((TOTAL_TOK + $3))
  jq -cn --arg m "$1" --arg s "$2" --argjson t "$3" --argjson c "$4" \
        --arg modelo_real "$ULT_MODELO_REAL" --arg motivo "$5" --arg medicao "$medicao" \
        --arg ts "$(date +"%Y-%m-%dT%H:%M:%S%z")" \
        '{ts:$ts, modelo:$m, modelo_real:$modelo_real, status:$s, tokens:$t, custo_usd:$c, medicao:$medicao, motivo:$motivo}' >> eventos.jsonl
  {
    echo "🚕 TokenXímetro ─ equivalente API"
    echo "─────────────────────────────────"
    jq -r '"\(.modelo)|\(.status)|\(.tokens)|\(.custo_usd)"' eventos.jsonl | \
      awk -F'|' '{printf "  %-8s %-10s %7.1fK tok  $%.4f\n", $1, $2, $3/1000, $4}'
    echo "─────────────────────────────────"
    printf "  TOTAL: %.1fK tok · \$%.4f\n" "$(echo "$TOTAL_TOK/1000" | bc -l)" "$TOTAL_CUSTO"
    [ "$MEDICAO_INCOMPLETA" -eq 1 ] && echo "  estimativa parcial; timeout não reporta uso final"
    echo "  bandeirada (assinatura): \$0"
  } > state.txt
  jq -s --argjson tc "$TOTAL_CUSTO" --argjson tt "$TOTAL_TOK" \
        --argjson incompleta "$MEDICAO_INCOMPLETA" \
     '{eventos:., total_custo_usd:$tc, total_tokens:$tt, medicao_incompleta:($incompleta == 1)}' \
     eventos.jsonl > state.json
  if [ "$ULT_TIMEOUT" -eq 1 ]; then
    echo "${Y}  💸 $1: medição parcial ($3 tok conhecidos) · custo est.: \$$(printf '%.4f' "$TOTAL_CUSTO")${N}"
  else
    echo "${Y}  💸 $1: \$$(printf '%.4f' "$4") ($3 tok) · acumulado: \$$(printf '%.4f' "$TOTAL_CUSTO")${N}"
  fi
}

# ── reset do código (mantém logs, estado e node_modules) ──────
resetar_codigo() {
  git -C "$REPO" checkout -- src package.json index.html "${PROTEGIDOS[@]}" 2>/dev/null
  git -C "$REPO" clean -fdq src tests 2>/dev/null
}

# ── degrau claude (haiku/fable) ────────────────────────────────
rodar_claude() { # $1 modelo  $2 prompt  $3 limite_segundos
  local session_id out rc
  session_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
  local flags=(-p --model "$1" --session-id "$session_id" --output-format json --dangerously-skip-permissions)
  ULT_TIMEOUT=0; ULT_RELATORIO=""; ULT_CUSTO=0; ULT_TOK=0; ULT_MODELO_REAL="$1"
  if [[ "$1" == *haiku* ]]; then
    out=$(cd "$REPO" && executar_com_limite "$3" env MAX_THINKING_TOKENS="$HAIKU_MAX_THINKING_TOKENS" claude "${flags[@]}" "$2" 2>"$BASE/claude_err.log")
    rc=$?
  else
    out=$(cd "$REPO" && executar_com_limite "$3" claude "${flags[@]}" --effort "$FABLE_EFFORT" "$2" 2>"$BASE/claude_err.log")
    rc=$?
  fi
  ULT_RC=$rc
  [ "$rc" -eq 124 ] && ULT_TIMEOUT=1
  medir_sessao_claude "$session_id" "$1"

  if jq -e . >/dev/null 2>&1 <<<"$out"; then
    ULT_CUSTO=$(jq -r '.total_cost_usd // 0' <<<"$out")
    ULT_TOK=$(jq -r '(.usage.input_tokens // 0) + (.usage.cache_creation_input_tokens // 0) + (.usage.cache_read_input_tokens // 0) + (.usage.output_tokens // 0)' <<<"$out")
    ULT_RELATORIO=$(jq -r '.result // empty' <<<"$out")
  fi
}

# ── degrau codex ───────────────────────────────────────────────
rodar_codex() { # $1 prompt
  local tin tcache tout thread_id rc
  ULT_TIMEOUT=0; ULT_RELATORIO=""; ULT_CUSTO=0; ULT_TOK=0; ULT_MODELO_REAL="$MODELO_CODEX"
  (cd "$REPO" && executar_com_limite "$LIMITE_CODEX" codex exec "${CODEX_MODEL_ARGS[@]}" --json "$1") \
    > "$BASE/codex_out.jsonl" 2> "$BASE/codex_err.log"
  rc=$?; ULT_RC=$rc
  [ "$rc" -eq 124 ] && ULT_TIMEOUT=1

  # fromjson? mantém utilizáveis os eventos completos emitidos antes de um timeout.
  tin=$(jq -Rrs '[split("\n")[] | fromjson? | .. | objects | select(has("input_tokens")) | .input_tokens] | max // 0' "$BASE/codex_out.jsonl")
  tcache=$(jq -Rrs '[split("\n")[] | fromjson? | .. | objects | select(has("cached_input_tokens")) | .cached_input_tokens] | max // 0' "$BASE/codex_out.jsonl")
  tout=$(jq -Rrs '[split("\n")[] | fromjson? | .. | objects | select(has("output_tokens")) | .output_tokens] | max // 0' "$BASE/codex_out.jsonl")
  ULT_TOK=$((tin + tout))
  ULT_CUSTO=$(echo "scale=6; (($tin - $tcache) * $CODEX_IN + $tcache * $CODEX_CACHED + $tout * $CODEX_OUT) / 1000000" | bc -l)
  ULT_RELATORIO=$(jq -Rrs '[split("\n")[] | fromjson? | select(.type == "item.completed" and .item.type == "agent_message") | .item.text] | last // empty' "$BASE/codex_out.jsonl")
  thread_id=$(jq -Rrs '[split("\n")[] | fromjson? | select(.type == "thread.started") | .thread_id] | first // empty' "$BASE/codex_out.jsonl")
  [ -n "$thread_id" ] && medir_sessao_codex "$thread_id"
}

# ── handoff entre os modelos ──────────────────────────────────
registrar_handoff() { # $1 modelo  $2 status  $3 motivo  $4 falhas
  {
    echo
    echo "===== HANDOFF: $1 ====="
    echo "STATUS: $2"
    echo "MODELO EXECUTADO: ${ULT_MODELO_REAL:-desconhecido}"
    echo "MOTIVO: $3"
    echo "TESTES RESTANTES: $4"
    echo
    echo "O QUE O MODELO RELATOU:"
    if [ -n "$ULT_RELATORIO" ]; then
      printf '%s\n' "$ULT_RELATORIO" | tail -40
    else
      echo "(sem resposta final; use o diff e os testes abaixo)"
    fi
    echo
    echo "O QUE ELE ALTEROU:"
    git -C "$REPO" status --short -- src package.json index.html
    git -C "$REPO" diff -- src package.json index.html | head -120
    while IFS= read -r arquivo; do
      echo "--- arquivo novo: $arquivo ---"
      sed -n '1,120p' "$REPO/$arquivo"
    done < <(git -C "$REPO" ls-files --others --exclude-standard -- src)
    if [ -f "$REPO/$MEMORIA_LOOP" ]; then
      echo "--- memória compartilhada: $MEMORIA_LOOP ---"
      tail -40 "$REPO/$MEMORIA_LOOP"
    fi
    echo
    echo "ÚLTIMO RESULTADO DE TESTES:"
    tail -60 /tmp/teste.out
    echo "===== FIM DO HANDOFF ====="
  } >> tentativas.log
}

memoria_para_prompt() {
  if [ -f "$REPO/$MEMORIA_LOOP" ]; then
    cat "$REPO/$MEMORIA_LOOP"
  else
    echo "(ainda não há lições registradas)"
  fi
}

prompt_com_memoria() {
  cat <<EOF
$PROMPT_BASE

MEMÓRIA ACUMULADA DO LOOP:
$(memoria_para_prompt)
EOF
}

contexto_para_proximo() {
  cat <<EOF
$(prompt_com_memoria)

CONTEXTO DE ESCALAÇÃO
Você é o próximo modelo da sequência. O código foi restaurado para o estado
inicial com o bug; as alterações dos modelos anteriores aparecem apenas no
handoff abaixo. Use-as como evidência, confirme as hipóteses e continue.

HISTÓRICO — O QUE FOI FEITO ATÉ AGORA:
$(tail -220 tentativas.log)
EOF
}

memoria_escrita() {
  [ -s "$REPO/$MEMORIA_LOOP" ] &&
    grep -q '^## Lições aprendidas' "$REPO/$MEMORIA_LOOP"
}

# ── uma tentativa completa, com diagnóstico de escalação ──────
# retorno: 0=resolveu 1=falhou/timeout
tentativa() { # $1 label  $2 runner...
  local label=$1; shift
  echo; echo "${B}▶ $label${N}"
  echo "=== $label $(date +"%Y-%m-%dT%H:%M:%S%z") ===" >> tentativas.log
  "$@"
  local testes_ok=0 codigo_modificado=0 falhas diff_hash motivo status
  verificar && testes_ok=1
  falhas=$(placar)
  git -C "$REPO" status --porcelain -- src package.json index.html | grep -q . && codigo_modificado=1

  if [ "$ULT_TIMEOUT" -eq 0 ] && [ "$testes_ok" -eq 1 ] &&
    { [ "$label" != "fable" ] || memoria_escrita; }; then
    registrar_handoff "$label" "resolveu" "-" 0
    registrar "$label" "resolveu ✓" "$ULT_TOK" "$ULT_CUSTO" "-"
    return 0
  fi

  # O Fable pode concluir o código e a memória instantes antes de o watchdog
  # encerrar a resposta final. Nesse caso, há evidência suficiente para seguir
  # ao Ato 2 sem aceitar timeouts incompletos dos modelos de escalonamento.
  if [ "$label" = "fable" ] && [ "$ULT_TIMEOUT" -eq 1 ] &&
    [ "$testes_ok" -eq 1 ] && [ "$codigo_modificado" -eq 1 ] && memoria_escrita; then
    motivo="testes verdes e memória escrita antes do timeout"
    registrar_handoff "$label" "resolveu no limite ✓" "$motivo" 0
    registrar "$label" "resolveu no limite ✓" "$ULT_TOK" "$ULT_CUSTO" "$motivo"
    echo "${G}  ✓ $motivo${N}"
    return 0
  fi

  diff_hash=$(git -C "$REPO" diff | md5sum | cut -d' ' -f1)
  if [ "$ULT_TIMEOUT" -eq 1 ]; then
    motivo="timeout após o limite da etapa"
    status="timeout ⏱"
  elif [ "$ULT_RC" -ne 0 ]; then
    motivo="runner terminou com código $ULT_RC"
    status="falhou ✗"
  elif [ "$diff_hash" == "$DIFF_ANTES" ] && [ -n "$DIFF_ANTES" ]; then
    motivo="estagnou (mesmo diff)"
    status="falhou ✗"
  elif [ "$falhas" -ge "$FALHAS_ANTES" ] && [ "$FALHAS_ANTES" -ne 99 ]; then
    motivo="estagnou (placar: $falhas failed)"
    status="falhou ✗"
  else
    motivo="falhou ($falhas failed)"
    status="falhou ✗"
  fi
  FALHAS_ANTES=$falhas; DIFF_ANTES=$diff_hash
  registrar_handoff "$label" "$status" "$motivo" "$falhas"
  registrar "$label" "$status" "$ULT_TOK" "$ULT_CUSTO" "$motivo"
  echo "${R}  ✗ $motivo${N}"
  resetar_codigo
  return 1
}

# ═══════════════════════════════════════════════════════════════
banner "PRE-FLIGHT"
for cmd in claude codex jq bc git perl uuidgen; do command -v $cmd >/dev/null || { echo "${R}✗ falta: $cmd${N}"; exit 1; }; done
CLAUDE_AUTH=$(claude auth status --json 2>/dev/null || echo '{}')
jq -e '.loggedIn == true' >/dev/null 2>&1 <<<"$CLAUDE_AUTH" || {
  echo "${R}✗ Claude CLI sem autenticação — rode: claude auth login${N}"
  exit 1
}
codex login status 2>&1 | grep -q "Logged in" || {
  echo "${R}✗ Codex CLI sem autenticação — rode: codex login${N}"
  exit 1
}
[ -d "$REPO/.git" ] || ( cd "$REPO" && git init -qb main && git add -A && git commit -qm "baseline: bug plantado" )
rm -f "$REPO/$MEMORIA_LOOP"
if [ -n "$(git -C "$REPO" status --porcelain -- . ":(exclude)$MEMORIA_LOOP")" ]; then
  echo "${R}✗ palco com alterações não commitadas — o reset apagaria arquivos do cenário${N}"
  git -C "$REPO" status --short
  echo "${Y}  Faça um commit do baseline do leilão antes de iniciar o take.${N}"
  exit 1
fi
verificar && { echo "${R}✗ testes já estão verdes — o bug sumiu?${N}"; exit 1; }
rm -f codex_out.jsonl claude_err.log codex_err.log state.json
: > eventos.jsonl; : > tentativas.log; : > state.txt
echo "${G}✓ bug confirmado ($(placar) failed) · palco limpo${N}"

banner "ATO 1 — A CORRIDA  (haiku ${LIMITE_HAIKU}s → ${LABEL_CODEX} ${LIMITE_CODEX}s → fable ${FABLE_EFFORT} ${LIMITE_FABLE}s)"
RESOLVIDO=""

# degrau 1: haiku, uma tentativa curta
tentativa "haiku" rodar_claude "$MODELO_HAIKU" "$PROMPT_BASE" "$LIMITE_HAIKU" && RESOLVIDO=haiku

# degrau 2: GPT-5.6 Luna low herda o pedido original + handoff do Haiku
if [ -z "$RESOLVIDO" ]; then
  sleep $PAUSA; echo "${Y}  ⬆ escalando para ${LABEL_CODEX} (herda o log de falhas)${N}"
  tentativa "$LABEL_CODEX" rodar_codex "$(contexto_para_proximo)" && RESOLVIDO="$LABEL_CODEX"
fi

# degrau 3: Fable herda o pedido + todos os handoffs e atualiza a memória
if [ -z "$RESOLVIDO" ]; then
  sleep $PAUSA; echo "${Y}  ⬆ escalando para o FABLE (herda tudo + escreve a lição)${N}"
  tentativa "fable" rodar_claude "$MODELO_FABLE" "$(contexto_para_proximo)" "$LIMITE_FABLE" && RESOLVIDO=fable
fi

[ -z "$RESOLVIDO" ] && { banner "💀 NINGUÉM RESOLVEU — take encerrado"; cat state.txt; exit 1; }
banner "✅ RESOLVIDO POR: $RESOLVIDO"
cat state.txt

# ═══════════════════════════════════════════════════════════════
# ATO 2 só faz sentido se quem matou foi o fable (e escreveu a lição)
if [ "$RESOLVIDO" != "fable" ]; then
  echo "${Y}⚠ $RESOLVIDO resolveu antes do fable — sem ato 2 neste take.${N}"
  echo "${Y}  (plano B: trocar pro bug reserva e regravar)${N}"; exit 0
fi
memoria_escrita || { echo "${R}✗ fable não escreveu $MEMORIA_LOOP — ato 2 seria cru. Verifique tentativas.log${N}"; exit 1; }

# commits separados: o script garante (não depende do agente)
git -C "$REPO" add -A ":!$MEMORIA_LOOP"
git -C "$REPO" commit -qm "fix: fable corrige a causa raiz"
git -C "$REPO" add -f "$MEMORIA_LOOP"
git -C "$REPO" commit -qm "memoria: modelos registram lições"

sleep $PAUSA
banner "ATO 2 — O RESET  (bug volta, lição fica)"
git -C "$REPO" revert --no-edit HEAD~1 >/dev/null  # mata SÓ o fix
verificar && { echo "${R}✗ revert não ressuscitou o bug${N}"; exit 1; }
echo "${G}✓ bug de volta ($(placar) failed) · $MEMORIA_LOOP preservado:${N}"
echo "${C}$(cat "$REPO/$MEMORIA_LOOP")${N}"

sleep $PAUSA
echo; echo "${B}▶ haiku#ato2 — ${LIMITE_HAIKU_MEMORIA}s, agora com a memória do fable${N}"
tentativa "haiku·m" rodar_claude "$MODELO_HAIKU" "$(prompt_com_memoria)" "$LIMITE_HAIKU_MEMORIA" \
  && banner "🏆 O HAIKU RESOLVEU SOZINHO — a lição desceu a escada" \
  || banner "😬 haiku falhou mesmo com a memória (analise tentativas.log)"

cat state.txt
echo
echo "${C}artefatos do take: eventos.jsonl · state.json · tentativas.log · corrida via tee${N}"
