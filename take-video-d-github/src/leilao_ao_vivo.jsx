import { useState, useEffect, memo } from "react";

// ── Dados iniciais do leilão ─────────────────────────────────────────────
const IMOVEIS_INICIAIS = [
  { id: "p1", nome: "Apartamento de 2 quartos", zona: "São Paulo, SP", lanceAtual: 185000, lances: 0 },
  { id: "p2", nome: "Casa de 3 quartos", zona: "Rio de Janeiro, RJ", lanceAtual: 420000, lances: 0 },
  { id: "p3", nome: "Terreno residencial", zona: "Brasília, DF", lanceAtual: 95000, lances: 0 },
  { id: "p4", nome: "Sala comercial", zona: "Belo Horizonte, MG", lanceAtual: 150000, lances: 0 },
];

const fmt = (valor) =>
  new Intl.NumberFormat("pt-BR", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 0,
  }).format(valor);

// ── Painel de estatísticas globais ───────────────────────────────────────
// Memoizado para evitar recálculos desnecessários a cada render do pai.
const StatsPanel = memo(function StatsPanel({ imoveis }) {
  const total = imoveis.reduce((s, p) => s + p.lanceAtual, 0);
  const maior = imoveis.reduce((m, p) => (p.lanceAtual > m ? p.lanceAtual : m), 0);
  const nLances = imoveis.reduce((s, p) => s + p.lances, 0);

  return (
    <div className="grid grid-cols-3 gap-3 mb-6">
      <div className="bg-slate-900 border border-slate-800 rounded-xl p-4">
        <div className="text-xs uppercase tracking-wider text-slate-500 mb-1">Total em lances</div>
        <div className="text-2xl font-semibold text-amber-400">{fmt(total)}</div>
      </div>
      <div className="bg-slate-900 border border-slate-800 rounded-xl p-4">
        <div className="text-xs uppercase tracking-wider text-slate-500 mb-1">Maior lance</div>
        <div className="text-2xl font-semibold text-slate-100">{fmt(maior)}</div>
      </div>
      <div className="bg-slate-900 border border-slate-800 rounded-xl p-4">
        <div className="text-xs uppercase tracking-wider text-slate-500 mb-1">Lances registrados</div>
        <div className="text-2xl font-semibold text-slate-100">{nLances}</div>
      </div>
    </div>
  );
});

// ── Cartão de imóvel ─────────────────────────────────────────────────────
function CartaoImovel({ imovel, selecionado, onSelecionar, onLance }) {
  const [valorCustom, setValorCustom] = useState("");

  return (
    <div
      onClick={() => onSelecionar(imovel.id)}
      className={
        "cursor-pointer rounded-xl border p-4 transition-colors " +
        (selecionado
          ? "border-amber-400 bg-slate-900 ring-1 ring-amber-400/40"
          : "border-slate-800 bg-slate-900/60 hover:border-slate-600")
      }
    >
      <div className="flex items-start justify-between gap-2">
        <div>
          <div className="font-medium text-slate-100 leading-tight">{imovel.nome}</div>
          <div className="text-xs text-slate-500 mt-0.5">{imovel.zona}</div>
        </div>
        {selecionado && (
          <span className="text-[10px] uppercase tracking-wider bg-amber-400/15 text-amber-300 border border-amber-400/30 rounded-full px-2 py-0.5 whitespace-nowrap">
            robô ativo
          </span>
        )}
      </div>

      <div className="mt-3 text-xl font-semibold text-amber-400">{fmt(imovel.lanceAtual)}</div>
      <div className="text-xs text-slate-500">{imovel.lances} lances</div>

      <div className="mt-3 flex gap-2">
        <button
          onClick={(e) => {
            e.stopPropagation();
            onLance(imovel.id, 500);
          }}
          className="bg-amber-500 hover:bg-amber-400 text-slate-950 text-sm font-semibold rounded-lg px-3 py-1.5"
        >
          + US$ 500
        </button>
        <input
          value={valorCustom}
          onClick={(e) => e.stopPropagation()}
          onChange={(e) => setValorCustom(e.target.value)}
          placeholder="Valor livre"
          className="w-24 bg-slate-950 border border-slate-700 rounded-lg px-2 py-1.5 text-sm text-slate-200 placeholder-slate-600 focus:outline-none focus:border-amber-400"
        />
        <button
          onClick={(e) => {
            e.stopPropagation();
            if (valorCustom) {
              onLance(imovel.id, valorCustom);
              setValorCustom("");
            }
          }}
          className="bg-slate-800 hover:bg-slate-700 text-slate-200 text-sm rounded-lg px-3 py-1.5"
        >
          Dar lance
        </button>
      </div>
    </div>
  );
}

// ── Aplicação ────────────────────────────────────────────────────────────
export default function LeilaoAoVivo() {
  const [imoveis, setImoveis] = useState(IMOVEIS_INICIAIS);
  const [selectedId, setSelectedId] = useState("p1");
  const [autoBidder, setAutoBidder] = useState(true);
  const [log, setLog] = useState([]);

  // Registra um lance em um imóvel e atualiza o histórico de atividade.
  const registarLance = (id, valor) => {
    const imovel = imoveis.find((p) => p.id === id);
    imovel.lanceAtual += valor;
    imovel.lances += 1;
    setImoveis(imoveis);
    setLog((anterior) =>
      [
        {
          hora: new Date().toLocaleTimeString("pt-BR"),
          texto: `Lance em ${imovel.nome} → ${fmt(imovel.lanceAtual)}`,
        },
        ...anterior,
      ].slice(0, 8)
    );
  };

  // Robô: a cada 3 segundos dá um lance de US$ 250 no imóvel selecionado.
  useEffect(() => {
    if (!autoBidder) return;
    const timer = setInterval(() => {
      registarLance(selectedId, 250);
    }, 3000);
    return () => clearInterval(timer);
  }, [autoBidder]);

  // Lista ordenada por lance mais alto, para os imóveis mais disputados aparecerem primeiro.
  const ordenados = imoveis.sort((a, b) => b.lanceAtual - a.lanceAtual);

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100 p-6 font-sans">
      <div className="max-w-4xl mx-auto">
        <div className="flex items-center justify-between mb-6">
          <div>
            <h1 className="text-xl font-semibold tracking-tight">Leilão ao Vivo</h1>
            <p className="text-sm text-slate-500">Leilão de imóveis</p>
          </div>
          <button
            onClick={() => setAutoBidder((v) => !v)}
            className={
              "text-sm rounded-lg px-3 py-1.5 border " +
              (autoBidder
                ? "border-emerald-500/40 bg-emerald-500/10 text-emerald-300"
                : "border-slate-700 bg-slate-900 text-slate-400")
            }
          >
            {autoBidder ? "● Robô ligado (US$ 250 / 3s)" : "○ Robô desligado"}
          </button>
        </div>

        <StatsPanel imoveis={imoveis} />

        <div className="grid grid-cols-1 gap-3 mb-6" style={{ gridTemplateColumns: "repeat(auto-fill, minmax(260px, 1fr))" }}>
          {ordenados.map((imovel, i) => (
            <CartaoImovel
              key={i}
              imovel={imovel}
              selecionado={imovel.id === selectedId}
              onSelecionar={setSelectedId}
              onLance={registarLance}
            />
          ))}
        </div>

        <div className="bg-slate-900 border border-slate-800 rounded-xl p-4">
          <div className="text-xs uppercase tracking-wider text-slate-500 mb-2">Atividade recente</div>
          {log.length === 0 ? (
            <div className="text-sm text-slate-600">Ainda sem lances nesta sessão.</div>
          ) : (
            <ul className="space-y-1">
              {log.map((entrada, i) => (
                <li key={i} className="text-sm text-slate-400">
                  <span className="text-slate-600 tabular-nums mr-2">{entrada.hora}</span>
                  {entrada.texto}
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
    </div>
  );
}
