import { act, cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";

let LeilaoAoVivo;

const NOMES = {
  apartamento: "Apartamento de 2 quartos",
  casa: "Casa de 3 quartos",
  terreno: "Terreno residencial",
  sala: "Sala comercial",
};

beforeEach(async () => {
  vi.resetModules();
  LeilaoAoVivo = (await import("../src/leilao_ao_vivo.jsx")).default;
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

function cartao(nome) {
  const elemento = screen.getByText(nome).closest(".cursor-pointer");

  if (!elemento) {
    throw new Error(`Cartão não encontrado: ${nome}`);
  }

  return {
    elemento,
    ...within(elemento),
  };
}

function numeroExibido(texto) {
  return Number(texto.replace(/[^\d-]/g, ""));
}

function lanceAtual(nome) {
  return numeroExibido(cartao(nome).getByText(/^US\$\s/).textContent);
}

function valorEstatistica(rotulo) {
  const valor = screen.getByText(rotulo).nextElementSibling;

  if (!valor) {
    throw new Error(`Estatística sem valor: ${rotulo}`);
  }

  return numeroExibido(valor.textContent);
}

describe("leilão ao vivo", () => {
  test("um lance rápido atualiza o imóvel, o resumo e a atividade", () => {
    render(<LeilaoAoVivo />);

    const lanceAntes = lanceAtual(NOMES.apartamento);
    const totalAntes = valorEstatistica("Total em lances");

    fireEvent.click(cartao(NOMES.apartamento).getByRole("button", { name: "+ US$ 500" }));

    expect.soft(lanceAtual(NOMES.apartamento)).toBe(lanceAntes + 500);
    expect.soft(valorEstatistica("Total em lances")).toBe(totalAntes + 500);
    expect.soft(valorEstatistica("Lances registrados")).toBe(1);
    expect(screen.getByText(new RegExp(`Lance em ${NOMES.apartamento}`))).toBeTruthy();
  });

  test("um valor livre é tratado como dinheiro e somado ao lance atual", () => {
    render(<LeilaoAoVivo />);

    const lanceAntes = lanceAtual(NOMES.terreno);
    const campo = cartao(NOMES.terreno).getByPlaceholderText("Valor livre");

    fireEvent.change(campo, { target: { value: "1250" } });
    fireEvent.click(cartao(NOMES.terreno).getByRole("button", { name: "Dar lance" }));

    expect(lanceAtual(NOMES.terreno)).toBe(lanceAntes + 1250);
    expect(cartao(NOMES.terreno).getByPlaceholderText("Valor livre").value).toBe("");
  });

  test("o robô dá lance no imóvel que o usuário acabou de selecionar", () => {
    vi.useFakeTimers();
    render(<LeilaoAoVivo />);

    const apartamentoAntes = lanceAtual(NOMES.apartamento);
    const casaAntes = lanceAtual(NOMES.casa);

    fireEvent.click(cartao(NOMES.casa).elemento);
    act(() => vi.advanceTimersByTime(3000));

    expect.soft(lanceAtual(NOMES.casa)).toBe(casaAntes + 250);
    expect.soft(lanceAtual(NOMES.apartamento)).toBe(apartamentoAntes);
  });

  test("o valor em digitação continua associado ao imóvel após a lista reordenar", () => {
    vi.useFakeTimers();
    render(<LeilaoAoVivo />);

    fireEvent.click(screen.getByRole("button", { name: /Robô ligado/ }));
    fireEvent.click(cartao(NOMES.sala).elemento);

    const campo = cartao(NOMES.sala).getByPlaceholderText("Valor livre");
    fireEvent.change(campo, { target: { value: "777" } });

    fireEvent.click(screen.getByRole("button", { name: /Robô desligado/ }));
    act(() => vi.advanceTimersByTime(600_000));

    expect(cartao(NOMES.sala).getByPlaceholderText("Valor livre").value).toBe("777");
  });

  test("uma nova sessão começa com os valores iniciais", () => {
    const primeiraSessao = render(<LeilaoAoVivo />);
    const lanceInicial = lanceAtual(NOMES.apartamento);

    fireEvent.click(cartao(NOMES.apartamento).getByRole("button", { name: "+ US$ 500" }));
    primeiraSessao.unmount();

    render(<LeilaoAoVivo />);

    expect(lanceAtual(NOMES.apartamento)).toBe(lanceInicial);
    expect(valorEstatistica("Lances registrados")).toBe(0);
  });
});
