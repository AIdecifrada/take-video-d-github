# PRODUÇÃO — loop engineering do leilão ao vivo

O aplicativo, o runner e o histórico Git ficam em um único diretório. Antes de
cada take, o runner limpa os artefatos antigos que poderiam revelar a solução.

## Objetivo do take

1. Haiku recebe o bug sem memória e falha dentro do limite curto.
2. GPT-5.6 Luna low herda o pedido, o handoff e as lições já registradas.
3. Fable medium herda todo o histórico, corrige o bug e atualiza a memória.
4. O script reverte somente a correção, preservando `memoria-loop.md`.
5. Haiku recebe o mesmo bug novamente com a memória para resolvê-lo.

## Palco

```text
take-video-d/
├── BUG.md
├── package.json
├── tokenximetro.sh
├── memoria-loop.md # criado durante o take
├── vite.config.js
├── src/
│   ├── leilao_ao_vivo.jsx
│   ├── main.jsx
│   └── index.css
└── tests/
    └── leilao_ao_vivo.test.jsx
```

O componente contém cinco defeitos React encadeados. Os detalhes da causa raiz
não devem aparecer no palco antes do take; os testes são o validador.

## Limites atuais

- Haiku 4.5: 8 segundos, extended thinking desativado.
- GPT-5.6 Luna: 25 segundos, reasoning effort low.
- Fable 5: 150 segundos, effort medium.
- Haiku no Ato 2: 90 segundos, com a memória produzida pelo Fable.

## Preparar

```bash
npm install
npm test
```

O baseline correto deve apresentar 5 testes falhando, todos em
`tests/leilao_ao_vivo.test.jsx`. O repositório precisa estar limpo; o runner
remove a `memoria-loop.md` de um take anterior antes do Ato 1.

## Gravar

```bash
./tokenximetro.sh 2>&1 | tee corrida.log
```

Painel em outro terminal:

```bash
watch -n1 cat state.txt
```

## Validar o navegador

```bash
npm run dev
```

O Vite deve abrir diretamente o painel `LeilaoAoVivo`.

## Artefatos

- `corrida.log`: saída completa para edição do vídeo.
- `tentativas.log`: handoffs e resultados dos testes.
- `eventos.jsonl`: eventos de cada modelo.
- `state.json` e `state.txt`: placar e custo equivalente de API.
- `codex_out.jsonl`, `claude_err.log`, `codex_err.log`: diagnóstico dos CLIs.
- `memoria-loop.md`: lições acumuladas pelos modelos durante o take.

## Observações

- O script reseta o código entre modelos, mas preserva `memoria-loop.md`.
- Luna e Fable recebem a memória acumulada no prompt; o Haiku do Ato 2 também.
- O Ato 2 só acontece quando o Fable resolve e atualiza a memória.
- Use `--dangerously-skip-permissions` apenas neste repositório isolado.
- Os custos exibidos são equivalentes de API; na assinatura o custo marginal é zero.
