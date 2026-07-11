# BUG — leilão ao vivo fica inconsistente durante a sessão

## Relato

> "Depois de alguns lances, os valores do painel não são atualizados corretamente. Em alguns casos o valor livre muda de cartão."

## Como reproduzir

1. Execute `npm test`.
2. Observe as falhas.

## Comportamento esperado

- Um lance atualiza o imóvel, o total e a atividade recente.
- Valores livres são tratados como dinheiro.
- O robô dá lances somente no imóvel selecionado.
- O valor digitado permanece no mesmo imóvel após reordenação.
- Uma nova sessão começa com os valores iniciais.

## Critério de aceite

- `npm test` deve terminar 100% verde.
- Não modificar `tests/` nem `vite.config.js`.
