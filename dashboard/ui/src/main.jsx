import React, { useEffect, useMemo, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  Activity, ArrowDownToLine, CircleDot, Clapperboard, Clock3, Film, GitCompareArrows,
  Heart, ListFilter, MonitorPlay, Radio, Route, Search, SquareDashed, Swords, WifiOff,
} from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import "./theme.css";

const statuses = {
  running: "Em andamento", queued: "Na fila", win: "Vitória", death: "Morte",
  timeout: "Tempo esgotado", stalled: "Sem progresso", aborted: "Interrompida",
  other_ending: "Outro final", exit: "Saída", restart: "Reinício", completed: "Encerrada", incomplete: "Incompleta",
};
const tone = {
  running: "border-lime-300/25 bg-lime-300/10 text-lime-200",
  win: "border-lime-300/25 bg-lime-300/10 text-lime-200",
  death: "border-rose-300/25 bg-rose-300/10 text-rose-200",
  stalled: "border-amber-300/25 bg-amber-300/10 text-amber-200",
  incomplete: "border-amber-300/25 bg-amber-300/10 text-amber-200",
};
const stages = ["", "Basement I", "Basement II", "Caves I", "Caves II", "Depths I", "Depths II", "Womb I", "Womb II"];
const number = new Intl.NumberFormat("pt-BR", { maximumFractionDigits: 1 });
const wallClock = new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit", second: "2-digit" });
const fmt = value => value == null ? "—" : number.format(value);
const seed = row => row?.seed || (row?.seed_id != null ? String(row.seed_id) : "Seed indisponível");
const floor = row => row?.floor || (row?.stage == null ? "—" : stages[row.stage] ? stages[row.stage] + " / equivalente" : "Andar " + row.stage);
const item = data => {
  const name = data?.name;
  const visible = name?.startsWith("#") ? name.slice(1).replace(/_NAME$/, "").toLowerCase()
    .split("_").map(word => word[0]?.toUpperCase() + word.slice(1)).join(" ") : name;
  return (visible || "Item " + (data?.id ?? data?.item_id ?? "desconhecido")) + (data?.quantity > 1 ? " ×" + data.quantity : "");
};
const elapsed = row => row?.elapsed == null ? "—" : Math.floor(row.elapsed / 60) + ":" + String(Math.floor(row.elapsed % 60)).padStart(2, "0");
const stamp = value => value ? wallClock.format(new Date(value)) : "—";
const attemptName = row => row?.id || row?.file?.replace(/\.log$/, "") || "Partida";
const group = row => row?.batch?.replace(/^\d{4}-\d{2}-\d{2}-/, "").replaceAll("-", " ");

function Status({ value }) {
  return <Badge variant="outline" className={tone[value]}>{statuses[value] || "Desconhecido"}</Badge>;
}

function useData() {
  const [data, setData] = useState(null);
  const [failedAt, setFailedAt] = useState(0);
  useEffect(() => {
    let loop;
    let closed = false;
    async function fetchData() {
      try {
        const response = await fetch("/api/runs", { cache: "no-store", signal: AbortSignal.timeout(2600) });
        if (!response.ok) throw new Error(response.status);
        const next = await response.json();
        if (!closed) { setData(next); setFailedAt(0); }
      } catch {
        if (!closed) setFailedAt(Date.now());
      } finally {
        if (!closed) loop = setTimeout(fetchData, 3000);
      }
    }
    fetchData();
    return () => { closed = true; clearTimeout(loop); };
  }, []);
  return { data, error: Boolean(failedAt), failedAt };
}

function useFrame(source, selective) {
  const [frame, setFrame] = useState(null);
  const [fresh, setFresh] = useState(false);
  const batch = source?.batch;
  const id = source?.id;
  useEffect(() => {
    setFresh(false);
    if (!batch || !id) return;
    let loop;
    let closed = false;
    let currentUrl;
    let previousUrl;
    const stream = encodeURIComponent(batch) + "/" + encodeURIComponent(id);
    const endpoint = selective ? "/api/frame/" + stream : "/api/frame";
    async function read() {
      try {
        const response = await fetch(endpoint, { cache: "no-store", signal: AbortSignal.timeout(1300) });
        if (!response.ok || response.headers.get("X-Isaac-Stream") !== stream) throw new Error("Quadro indisponível");
        const received = await response.blob();
        if (closed) return;
        if (previousUrl) URL.revokeObjectURL(previousUrl);
        previousUrl = currentUrl;
        currentUrl = URL.createObjectURL(received);
        setFrame({ url: currentUrl, batch, id, at: Date.now() });
        setFresh(true);
      } catch {
        if (!closed) setFresh(false);
      } finally {
        if (!closed) loop = setTimeout(read, document.hidden ? 1800 : 450);
      }
    }
    read();
    return () => {
      closed = true;
      clearTimeout(loop);
      if (currentUrl) URL.revokeObjectURL(currentUrl);
      if (previousUrl) URL.revokeObjectURL(previousUrl);
      setFrame(null);
    };
  }, [batch, id, selective]);
  return { frame: frame?.batch === batch && frame?.id === id ? frame : null, fresh };
}

function Metric({ icon: Icon, title, value, detail }) {
  return <div className="min-w-0 px-3.5 py-3 sm:px-5">
    <div className="flex items-center gap-1.5 text-xs text-muted-foreground sm:text-sm"><Icon className="size-3.5 shrink-0" aria-hidden="true" />{title}</div>
    <div className="mt-1 break-words font-mono text-sm font-semibold sm:text-lg">{value}</div>
    {detail && <span className="text-xs text-muted-foreground">{detail}</span>}
  </div>;
}

function Video({ run, video, selective }) {
  const [view, setView] = useState("live");
  useEffect(() => { setView(run?.replay && run.status !== "running" ? "replay" : "live"); }, [run?.key, run?.status, run?.replay]);
  const replay = view === "replay" && run?.replay;
  const { frame, fresh } = useFrame(!replay && run?.status === "running" ? video : null, selective);
  const live = !replay && fresh && frame;
  const seconds = video?.latest_lag_s ?? video?.lag_s;
  const state = replay ? "Trecho gravado" : live ? "Ao vivo com atraso" : run?.status === "running" ? "Transmissão parada" : "Sem transmissão ao vivo";
  return <Card className="gap-0 overflow-hidden py-0">
    <CardHeader className="flex flex-row items-center justify-between gap-2 px-4 py-3 sm:px-5">
      <CardTitle className="flex items-center gap-2 text-base"><MonitorPlay className="size-4 text-primary" aria-hidden="true" /> Janela do Isaac</CardTitle>
      <div className="flex flex-wrap justify-end gap-2">
        {run?.replay && run.status === "running" && <Button size="sm" variant="secondary" onClick={() => setView(replay ? "live" : "replay")}>{replay ? "Ver ao vivo" : "Ver gravação"}</Button>}
        <Badge variant="outline" className={live ? tone.running : !replay && run?.status === "running" ? tone.stalled : ""}>
          {live ? <Radio aria-hidden="true" /> : replay ? <Film aria-hidden="true" /> : <WifiOff aria-hidden="true" />}{state}
        </Badge>
      </div>
    </CardHeader>
    <div className="scene relative aspect-video overflow-hidden border-y border-border">
      {replay ? <video controls muted playsInline preload="metadata" src={run.replay} aria-label="Trecho gravado da partida" />
        : frame && <img className={fresh ? "" : "frame-stopped"} src={frame.url} alt="Quadro da janela do Isaac" />}
      {!replay && !live && <div className="scene-film absolute inset-0 grid place-content-center p-6 text-center">
        <SquareDashed className="mx-auto mb-3 size-9 text-primary/65" aria-hidden="true" />
        <p className="text-lg font-semibold">{run?.status === "running" ? "Aguardando quadros do jogo" : "Janela sem vídeo"}</p>
        <p className="mx-auto mt-1 max-w-sm text-sm text-muted-foreground">{run?.status === "running" ? "A telemetria pode continuar chegando durante a interrupção." : "Quando houver uma transmissão ou gravação, ela aparecerá aqui."}</p>
      </div>}
      {live && <Badge className="absolute bottom-3 left-3 border-lime-300/30 bg-black/75 font-mono text-lime-200" variant="outline"> {stamp(frame.at)}{typeof seconds === "number" ? " · atraso ~" + fmt(seconds) + " s" : ""}</Badge>}
    </div>
    <div className="metric-line grid grid-cols-2 sm:grid-cols-4">
      <Metric icon={Route} title="Andar" value={floor(run)} />
      <Metric icon={Swords} title="Salas" value={fmt(run?.rooms)} detail={run?.cleared == null ? null : fmt(run.cleared) + " limpas"} />
      <Metric icon={Heart} title="Vida" value={run?.hp == null ? "—" : fmt(run.hp / 2) + " ♥"} detail={run?.damage == null ? null : fmt(run.damage / 2) + " perdidos"} />
      <Metric icon={Clock3} title="Tempo" value={elapsed(run)} detail={run?.elapsed == null ? null : run.clock === "wall" ? "Relógio de parede" : "Estimado por ticks"} />
    </div>
  </Card>;
}

function FloorCard({ entry, run }) {
  const offers = entry.offers ?? [];
  const bosses = (entry.rooms ?? []).filter(room => room.boss);
  const route = entry.route ?? [];
  const bossDeaths = (entry.boss_events ?? []).filter(event => event.event === "boss_death");
  const inventory = entry.active_state ?? [];
  const uses = entry.active_use ?? [];
  const ready = entry.d6_pedestal_ready ?? [];
  return <Card className="gap-3 py-4">
    <CardHeader><CardTitle>{entry.stage === run.stage && run.floor ? run.floor : floor(entry)}</CardTitle>
      <CardDescription>{fmt(entry.rooms?.length)} salas · {fmt(entry.cleared)} limpas · {fmt(entry.damage / 2)} ♥ perdidos na auditoria</CardDescription>
    </CardHeader>
    <CardContent className="space-y-3 text-sm">
      {route.length > 0 && <div><h3 className="mb-1 font-semibold">Rota com revisitas</h3><ol className="flex flex-wrap gap-1.5">
        {route.slice(0, 24).map((visit, i) => <li className="route-chip rounded-md border border-border bg-background px-1.5 py-1 text-center font-mono text-xs" title={"Visita " + (i + 1)} key={i}>{visit.room}</li>)}
      </ol>{route.length > 24 && <p className="mt-1 text-muted-foreground">Mais visitas no JSON.</p>}</div>}
      {bosses.length > 0 && <div><h3 className="font-semibold">Chefes</h3><ul className="mt-1 space-y-1 text-muted-foreground">
        {bosses.map(boss => <li key={boss.id}>{boss.name || "Sala " + boss.id} · {boss.cleared ? "Limpa" : bossDeaths.some(event => event.room === boss.id) ? "Chefe derrotado" : "Sem limpeza registrada"}</li>)}
      </ul></div>}
      {entry.items?.length > 0 && <div><h3 className="font-semibold">Aquisições em ordem</h3><ol className="mt-1 list-inside list-decimal space-y-1 text-muted-foreground">
        {entry.items.slice(0, 12).map((offer, i) => <li key={i}>{item(offer)}{offer.room == null ? "" : " · sala " + offer.room}</li>)}
      </ol></div>}
      {offers.length > 0 && <div><h3 className="font-semibold">Ofertas e pedestais</h3><ul className="mt-1 space-y-1 text-muted-foreground">
        {offers.slice(0, 12).map((offer, i) => <li key={i}>{offer.hidden ? "Item oculto" : item(offer)} · {offer.shop ? "Loja · " + fmt(offer.price) + " moedas" : "Pedestal"} · sala {fmt(offer.room)}</li>)}
      </ul></div>}
      {(inventory.length > 0 || uses.length > 0 || ready.length > 0) && <div><h3 className="font-semibold">Itens ativos</h3><ul className="mt-1 space-y-1 text-muted-foreground">
        {inventory.slice(-8).map((event, i) => <li key={"s" + i}>{item(event)} · carga {fmt(event.charge)}{event.battery_charge ? " · bateria " + fmt(event.battery_charge) : ""}</li>)}
        {uses.slice(-8).map((event, i) => <li key={"u" + i}>{item(event)} usado{event.room == null ? "" : " · sala " + event.room}</li>)}
        {ready.slice(-8).map((event, i) => <li key={"d" + i}>D6 pronto · {event.hidden ? "Item oculto" : item(event)} · sala {fmt(event.room)}</li>)}
      </ul></div>}
    </CardContent>
  </Card>;
}

function Compare({ data, select }) {
  return <div className="space-y-4">
    <Card className="gap-3 py-4"><CardHeader><CardTitle>Desempenho por política</CardTitle><CardDescription>Tentativas encerradas fora dos diagnósticos.</CardDescription></CardHeader>
      <CardContent className="overflow-x-auto">
        {data?.policies?.length ? <table className="w-full min-w-[610px] text-left text-sm"><thead className="text-muted-foreground"><tr>{["Política", "Tentativas", "Seeds únicas", "Vitórias", "Andar máximo", "Dano mediano"].map(name => <th key={name} className="p-2 font-medium">{name}</th>)}</tr></thead>
          <tbody>{data.policies.map(policy => <tr key={policy.policy} className="border-t border-border"><th className="p-2 font-medium">{policy.policy}</th>{[policy.attempts, policy.seeds, policy.wins, policy.max_stage, policy.median_damage == null ? null : policy.median_damage / 2].map((v, i) => <td className="p-2 font-mono" key={i}>{fmt(v)}</td>)}</tr>)}</tbody>
        </table> : <p className="text-sm text-muted-foreground">Ainda não há resultados encerrados.</p>}
      </CardContent>
    </Card>
    <Card className="gap-3 py-4"><CardHeader><CardTitle>Pares de desenvolvimento</CardTitle><CardDescription>Mesma seed e lote, duas políticas.</CardDescription></CardHeader>
      <CardContent className="grid gap-2 md:grid-cols-3">{data?.pairs?.length ? data.pairs.map(pair => <div key={pair.batch + pair.pair} className="rounded-lg border border-border p-3">
        <h3 className="font-mono font-semibold">{pair.seed}</h3><p className="mb-2 text-xs text-muted-foreground">{pair.batch}</p>
        {pair.attempts.map(key => data.runs.find(row => row.key === key)).filter(Boolean).map(row => <button key={row.key} onClick={() => select(row.key)} className="mb-1 flex w-full items-center justify-between gap-2 rounded-md px-2 py-1.5 text-left text-sm hover:bg-accent">
          <span className="min-w-0 break-words">{row.policy}<span className="block text-xs text-muted-foreground">{floor(row)} · {fmt(row.cleared)} limpas</span></span><Status value={row.status} />
        </button>)}
      </div>) : <p className="text-sm text-muted-foreground">Sem pares completos.</p>}</CardContent>
    </Card>
  </div>;
}

function RunList({ rows, chosen, select, total }) {
  const [query, setQuery] = useState("");
  const [policy, setPolicy] = useState("");
  const [status, setStatus] = useState("");
  const [scope, setScope] = useState("run");
  const policies = useMemo(() => [...new Set(rows.map(row => row.policy).filter(Boolean))].sort(), [rows]);
  const results = rows.filter(row =>
    (!scope || scope === row.scope) && (!policy || policy === row.policy) && (!status || status === row.status)
    && (!query.trim() || seed(row).toUpperCase().includes(query.trim().toUpperCase()) || attemptName(row).toUpperCase().includes(query.trim().toUpperCase())));
  return <Card className="min-h-0 gap-3 py-4">
    <CardHeader className="flex flex-row items-center justify-between"><CardTitle className="flex items-center gap-2"><ListFilter className="size-4 text-primary" aria-hidden="true" /> Partidas</CardTitle><Badge variant="secondary">{fmt(total)} registradas</Badge></CardHeader>
    <CardContent className="min-w-0 space-y-3">
      <label className="relative block"><Search className="pointer-events-none absolute left-2.5 top-2.5 size-4 text-muted-foreground" aria-hidden="true" /><Input aria-label="Buscar seed ou tentativa" value={query} onChange={e => setQuery(e.target.value)} placeholder="Seed ou tentativa" type="search" className="pl-8" /></label>
      <div className="grid grid-cols-2 gap-2">
        <NativeSelect aria-label="Política" value={policy} onChange={e => setPolicy(e.target.value)} className="w-full"><NativeSelectOption value="">Todas as políticas</NativeSelectOption>{policies.map(p => <NativeSelectOption value={p} key={p}>{p}</NativeSelectOption>)}</NativeSelect>
        <NativeSelect aria-label="Status" value={status} onChange={e => setStatus(e.target.value)} className="w-full"><NativeSelectOption value="">Todos os estados</NativeSelectOption>{Object.entries(statuses).map(([code, name]) => <NativeSelectOption value={code} key={code}>{name}</NativeSelectOption>)}</NativeSelect>
        <NativeSelect aria-label="Escopo" value={scope} onChange={e => setScope(e.target.value)} className="w-full"><NativeSelectOption value="run">Partidas</NativeSelectOption><NativeSelectOption value="diagnostic">Diagnósticos</NativeSelectOption><NativeSelectOption value="">Todos</NativeSelectOption></NativeSelect>
        <span className="self-center text-right text-xs text-muted-foreground">{fmt(results.length)} no filtro</span>
      </div>
      <div className="max-h-[22rem] space-y-1.5 overflow-auto pr-1 lg:max-h-[29rem]">
        {results.length ? results.map(row => <button key={row.key} type="button" aria-pressed={chosen === row.key} onClick={() => select(row.key)}
          className="flex w-full items-start justify-between gap-2 rounded-lg border border-transparent bg-muted/35 p-2.5 text-left hover:bg-accent aria-pressed:border-primary/40 aria-pressed:bg-primary/10">
          <span className="min-w-0"><span className="block font-mono text-sm font-semibold">{seed(row)}</span>
            <span className="block truncate text-xs text-muted-foreground">{attemptName(row)} · {group(row)}</span>
            <span className="mt-0.5 block break-words text-xs text-muted-foreground">{row.policy || "Política indisponível"}</span>
          </span><span className="flex shrink-0 flex-col items-end gap-1"><Status value={row.status} /><span className="text-xs text-muted-foreground">{elapsed(row)}</span></span>
        </button>) : <p className="py-2 text-sm text-muted-foreground">{rows.length ? "Nenhuma partida corresponde aos filtros." : "Nenhuma captura disponível."}</p>}
      </div>
    </CardContent>
  </Card>;
}

function App() {
  const { data, error, failedAt } = useData();
  const [selection, setSelection] = useState(() => {
    try { return decodeURIComponent(location.hash.slice(1)); } catch { return ""; }
  });
  const [detailTab, setDetailTab] = useState("route");
  const stale = error && data && failedAt - Date.parse(data.updated_at) > 45000;
  const runs = useMemo(() => (data?.runs ?? []).map(row => stale && ["running", "queued"].includes(row.status)
    ? { ...row, status: "incomplete" } : row).sort((left, right) => {
    const rank = row => row.status === "running" ? 0 : row.status === "queued" ? 1 : row.scope === "run" ? 2 : 3;
    return rank(left) - rank(right) || right.batch.localeCompare(left.batch);
  }), [data, stale]);
  const selective = Array.isArray(data?.videos);
  const videos = selective ? data.videos : data?.video ? [data.video] : [];
  const sourceFor = row => videos.find(source => row?.batch === source.batch && row?.id === source.id);
  const chosen = runs.find(row => row.key === selection)
    ?? runs.find(row => row.status === "running" && sourceFor(row)) ?? runs[0];
  const natural = runs.filter(row => row.scope === "run");
  const history = chosen?.timeline ?? [];
  function select(key) {
    setSelection(key);
    historyReplace(key);
    setDetailTab("route");
  }
  return <>
    <header className="border-b border-border bg-card">
      <div className="mx-auto flex max-w-[92rem] flex-wrap items-center justify-between gap-2 px-4 py-3 sm:px-6">
        <a href="/" className="flex items-center gap-2.5 font-semibold tracking-tight"><span className="grid size-8 place-items-center rounded-md border border-primary/30 bg-primary/10 text-primary"><Activity className="size-4" /></span> Isaac Agent Lab</a>
        <div className="flex items-center gap-3"><span className="flex items-center gap-1.5 text-xs text-muted-foreground" role="status"><CircleDot className={error ? "size-3 text-amber-200" : "size-3 text-primary"} />{error ? "Telemetria desconectada" : data ? "Atualizado às " + stamp(data.updated_at) : "Lendo capturas"}</span>
          <Button asChild variant="outline" size="sm"><a href="/api/runs" download="isaac-capturas.json"><ArrowDownToLine /> JSON</a></Button>
        </div>
      </div>
    </header>
    <main className="mx-auto max-w-[92rem] space-y-4 px-4 py-5 sm:px-6 sm:py-7">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div><p className="mb-1 text-sm capitalize text-muted-foreground">{group(chosen) || "Capturas locais"}</p>
          <h1 className="text-3xl font-semibold tracking-tight sm:text-4xl">{chosen ? attemptName(chosen) : "Painel de partidas"}{chosen && <span className="ml-3 inline-block align-middle"><Status value={chosen.status} /></span>}</h1>
          {chosen && <p className="mt-1 break-words text-sm text-muted-foreground"><span className="font-mono">{seed(chosen)}</span>{chosen.policy ? " · " + chosen.policy : ""}</p>}</div>
        <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
          <Badge variant="outline">{fmt(natural.filter(row => row.status === "running").length)} ativas</Badge>
          <Badge variant="outline">{fmt(natural.filter(row => row.terminal).length)} encerradas</Badge>
          <Badge variant="outline">{fmt(data?.pairs?.length ?? 0)} pares válidos</Badge>
        </div>
      </div>
      {(error || !!data?.issues) && <p role="status" className="rounded-lg border border-amber-300/20 bg-amber-300/10 px-3 py-2 text-sm text-amber-100">{error ? "Conexão indisponível. Exibindo a última leitura disponível." : fmt(data.issues) + " capturas ou manifestos com registros ilegíveis."}</p>}
      <div className="grid gap-4 lg:grid-cols-[minmax(0,2.2fr)_minmax(300px,1fr)]">
        <Video run={chosen} video={error ? null : sourceFor(chosen)} selective={selective} />
        <RunList rows={runs} total={runs.length} chosen={chosen?.key} select={select} />
      </div>
      {chosen?.navigation?.open_blocked_door && chosen.navigation.idle_ticks >= 900 && <p className="rounded-lg border border-amber-300/20 bg-amber-300/10 px-3 py-2 text-sm text-amber-100">
        Navegação: porta aberta marcada como bloqueada na sala {fmt(chosen.navigation.room)} após {fmt(chosen.navigation.idle_ticks)} ticks sem progresso.
      </p>}
      <Tabs value={detailTab} onValueChange={setDetailTab} className="gap-3">
        <TabsList aria-label="Dados da partida"><TabsTrigger value="route"><Route /> Rota e eventos</TabsTrigger><TabsTrigger value="compare"><GitCompareArrows /> Comparação</TabsTrigger></TabsList>
        <TabsContent value="route" className="space-y-3">
          <h2 className="text-lg font-semibold">Histórico por andar</h2>
          {history.length ? <div className="grid items-start gap-3 md:grid-cols-2 xl:grid-cols-3">{[...history].reverse().map((entry, i) => <FloorCard entry={entry} run={chosen} key={entry.stage + "-" + i} />)}</div>
            : <Card className="py-5"><CardContent className="text-sm text-muted-foreground">{chosen ? "Nenhuma auditoria por andar disponível." : "Selecione uma partida quando houver capturas."}</CardContent></Card>}
        </TabsContent>
        <TabsContent value="compare"><Compare data={data} select={select} /></TabsContent>
      </Tabs>
      <footer className="flex items-center gap-2 pb-1 text-xs text-muted-foreground"><Clapperboard className="size-4" aria-hidden="true" /> Capturas locais do motor</footer>
    </main>
  </>;
}

function historyReplace(key) {
  const next = new URL(location.href);
  next.hash = encodeURIComponent(key);
  window.history.replaceState(null, "", next);
}

const mount = document.getElementById("root");
if (mount) createRoot(mount).render(<App />);
