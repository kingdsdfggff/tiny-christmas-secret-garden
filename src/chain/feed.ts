import { useSyncExternalStore } from 'react'
import { createPublicClient, getAddress, http, isAddress, parseAbiItem, type Address, type PublicClient } from 'viem'
import { arcTestnet } from 'viem/chains'
import { t } from '@/i18n'
import { getUsdc, requireChain } from '@/onchain-facts'

/** Networks the Gift Plaza can read. Mainnet access is read-only public log queries; the app never sends mainnet transactions. */
export const FEED_CHAINS = [
  { id: arcTestnet.id, label: 'Arc Testnet' },
  { id: 5042, label: 'Arc Mainnet (read-only)' },
] as const
export type FeedChainId = (typeof FEED_CHAINS)[number]['id']

export interface Transfer {
  key: string
  hash: string
  block: bigint
  from: Address
  to: Address
  value: bigint
}

const TRANSFER = parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 value)')
const clients = new Map<number, PublicClient>()
const ZERO = '0x0000000000000000000000000000000000000000'

function client(chainId: number): PublicClient {
  let c = clients.get(chainId)
  if (!c) {
    c = createPublicClient({ transport: http(requireChain(chainId).rpcUrls[0]) })
    clients.set(chainId, c)
  }
  return c
}

export const usdcAddress = (chainId: number) => {
  const u = getUsdc(chainId)
  if (!u) throw new Error('USDC is not deployed on this chain')
  return u.address as Address
}

export const getHead = (chainId: number) => client(chainId).getBlockNumber()

type Side = Address | Address[] | undefined

async function logsFor(chainId: number, fromBlock: bigint, toBlock: bigint, from: Side, to: Side): Promise<Transfer[]> {
  const logs = await client(chainId).getLogs({
    address: usdcAddress(chainId),
    event: TRANSFER,
    args: { from, to },
    fromBlock,
    toBlock,
  })
  return logs
    .filter((l) => l.args.from && l.args.to && l.args.value !== undefined && l.blockNumber !== null)
    .map((l) => ({ key: `${l.transactionHash}:${l.logIndex}`, hash: l.transactionHash ?? '', block: l.blockNumber ?? 0n, from: l.args.from as Address, to: l.args.to as Address, value: l.args.value as bigint }))
    .filter((t) => t.from !== t.to && t.from !== ZERO && t.to !== ZERO)
}

/** Query a block range, halving the window when the node refuses it. */
async function rangeSafe(chainId: number, a: bigint, b: bigint, from: Side, to: Side, depth = 0): Promise<Transfer[]> {
  try {
    return await logsFor(chainId, a, b, from, to)
  } catch (err) {
    if (b - a < 50n || depth > 6) throw err
    const mid = a + (b - a) / 2n
    const left = await rangeSafe(chainId, a, mid, from, to, depth + 1)
    const right = await rangeSafe(chainId, mid + 1n, b, from, to, depth + 1)
    return [...left, ...right]
  }
}

/** Scan [head - lookback, head] newest first in bounded chunks. */
export async function scan(chainId: number, lookback: bigint, queries: { from?: Side; to?: Side }[], onProgress?: (done: number, total: number) => void): Promise<{ transfers: Transfer[]; head: bigint }> {
  const head = await getHead(chainId)
  const start = head > lookback ? head - lookback : 0n
  const chunk = 2000n
  const ranges: [bigint, bigint][] = []
  for (let hi = head; hi >= start; hi -= chunk) ranges.push([hi - chunk + 1n > start ? hi - chunk + 1n : start, hi])
  const out = new Map<string, Transfer>()
  let done = 0
  const queue = [...ranges]
  const worker = async () => {
    for (let r = queue.shift(); r; r = queue.shift()) {
      for (const q of queries) for (const t of await rangeSafe(chainId, r[0], r[1], q.from, q.to)) out.set(t.key, t)
      onProgress?.(++done, ranges.length)
    }
  }
  await Promise.all([worker(), worker(), worker()])
  return { transfers: [...out.values()].sort((x, y) => (x.block === y.block ? 0 : x.block < y.block ? -1 : 1)), head }
}

export interface GraphNode {
  address: Address
  count: number
  inVol: bigint
  outVol: bigint
  vol: bigint
  focus: boolean
}
export interface GraphEdge {
  key: string
  from: Address
  to: Address
  count: number
  vol: bigint
}
export interface Graph {
  focus: Address
  nodes: GraphNode[]
  edges: GraphEdge[]
  transfers: Transfer[]
  head: bigint
  lookback: bigint
}

export const parseAddress = (v: string): Address | null => (isAddress(v.trim(), { strict: false }) ? getAddress(v.trim()) : null)

/** Build an address's pass network: its counterparties plus transfers among those counterparties. */
export async function loadGraph(chainId: number, focus: Address, lookback: bigint, onProgress?: (msg: string) => void): Promise<Graph> {
  onProgress?.(t('plaza.scan1'))
  const first = await scan(chainId, lookback, [{ from: focus }, { to: focus }], (d, total) => onProgress?.(t('plaza.scan2', { d, t: total })))
  const stats = new Map<Address, GraphNode>()
  const bump = (a: Address, inV: bigint, outV: bigint) => {
    const n = stats.get(a) ?? { address: a, count: 0, inVol: 0n, outVol: 0n, vol: 0n, focus: a === focus }
    n.count++
    n.inVol += inV
    n.outVol += outV
    n.vol += inV + outV
    stats.set(a, n)
  }
  for (const t of first.transfers) {
    if (t.from === focus) bump(t.to, 0n, t.value)
    else if (t.to === focus) bump(t.from, t.value, 0n)
  }
  const neighbours = [...stats.values()].sort((a, b) => (b.count !== a.count ? b.count - a.count : a.vol < b.vol ? 1 : -1)).slice(0, 28)
  const set = new Set(neighbours.map((n) => n.address))
  let transfers = first.transfers.filter((t) => t.from === focus ? set.has(t.to) : t.to === focus && set.has(t.from))
  if (neighbours.length > 1) {
    onProgress?.(t('plaza.scan3'))
    const addrs = neighbours.map((n) => n.address)
    const second = await scan(chainId, lookback, [{ from: addrs, to: addrs }])
    transfers = [...transfers, ...second.transfers.filter((t) => set.has(t.from) && set.has(t.to))]
  }
  transfers.sort((x, y) => (x.block < y.block ? -1 : x.block > y.block ? 1 : 0))
  const edges = new Map<string, GraphEdge>()
  for (const t of transfers) {
    const key = `${t.from}>${t.to}`
    const e = edges.get(key) ?? { key, from: t.from, to: t.to, count: 0, vol: 0n }
    e.count++
    e.vol += t.value
    edges.set(key, e)
  }
  const focusNode: GraphNode = { address: focus, count: first.transfers.length, inVol: 0n, outVol: 0n, vol: 0n, focus: true }
  for (const t of first.transfers) {
    if (t.to === focus) focusNode.inVol += t.value
    else focusNode.outVol += t.value
  }
  focusNode.vol = focusNode.inVol + focusNode.outVol
  return { focus, nodes: [focusNode, ...neighbours], edges: [...edges.values()], transfers: [...new Map(transfers.map((t) => [t.key, t])).values()], head: first.head, lookback }
}

/* ---------- live feed ---------- */
export interface LiveState {
  chainId: number
  status: 'idle' | 'loading' | 'live' | 'error'
  head: bigint
  recent: Transfer[]
  seen: number
  error?: string
}
let live: LiveState = { chainId: arcTestnet.id, status: 'idle', head: 0n, recent: [], seen: 0 }
const liveListeners = new Set<() => void>()
const gifts: Transfer[] = []
let pollTimer: ReturnType<typeof setTimeout> | undefined
let lastBlock = 0n
let running = 0

function setLive(p: Partial<LiveState>) {
  live = { ...live, ...p }
  for (const l of liveListeners) l()
}
export const liveFeed = {
  get: () => live,
  drainGifts: () => gifts.splice(0, gifts.length),
  start(chainId: number) {
    this.stop()
    const run = ++running
    setLive({ chainId, status: 'loading', recent: [], seen: 0, error: undefined })
    gifts.length = 0
    const tick = async () => {
      if (run !== running) return
      try {
        const head = await getHead(chainId)
        if (lastBlock === 0n) lastBlock = head > 400n ? head - 400n : 0n
        if (head > lastBlock) {
          const from = lastBlock + 1n
          const to = head - from > 1500n ? from + 1500n : head
          const fresh = await rangeSafe(chainId, from, to, undefined, undefined)
          lastBlock = to
          if (run !== running) return
          const recent = [...live.recent, ...fresh].slice(-250)
          for (const t of fresh.slice(-40)) gifts.push(t)
          if (gifts.length > 80) gifts.splice(0, gifts.length - 80)
          setLive({ status: 'live', head, recent, seen: live.seen + fresh.length })
        } else setLive({ status: 'live', head })
      } catch (e) {
        if (run === running) setLive({ status: 'error', error: e instanceof Error ? e.message.split('\n')[0] : 'RPC error' })
      }
      if (run === running) pollTimer = setTimeout(() => void tick(), 2500)
    }
    lastBlock = 0n
    void tick()
  },
  stop() {
    running++
    clearTimeout(pollTimer)
    setLive({ status: 'idle' })
  },
}
export function useLive<T>(sel: (s: LiveState) => T): T {
  return useSyncExternalStore(
    (l) => {
      liveListeners.add(l)
      return () => liveListeners.delete(l)
    },
    () => sel(live),
  )
}

export interface TxProof {
  status: 'success' | 'reverted'
  block: bigint
  from: Address
  to: Address | null
  gasUsed: bigint
}

/** Reads a transaction straight from the chain RPC, so a user can verify a transfer without a block explorer. */
export async function getTxProof(chainId: number, hash: string): Promise<TxProof> {
  const c = client(chainId)
  const [receipt, tx] = await Promise.all([c.getTransactionReceipt({ hash: hash as `0x${string}` }), c.getTransaction({ hash: hash as `0x${string}` })])
  return { status: receipt.status, block: receipt.blockNumber, from: tx.from, to: tx.to, gasUsed: receipt.gasUsed }
}
