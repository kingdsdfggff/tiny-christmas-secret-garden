# Tiny Christmas: The Secret Garden (USDC adventure on Arc)

> Built with Arc Studio - money-powered apps in minutes

Project memory for future agents.

## What This App Does

A 3D Christmas adventure (React Three Fiber), tiny girl in a giant snowy garden. 17 quests across 4 chapters (lawn, grove, pond, ruins) + Sky Ruins bonus. Controls: WASD, mouse-drag camera, Space jump, click attack, E, I, M, P (photo), G (plaza). All shop purchases are paid in USDC on Arc Testnet through `contracts/ChristmasShop.sol`. A Gift Plaza zone (reached by portal, the G key or the map) visualises USDC `Transfer` logs as gifts passed between elves and builds an address's counterparty graph.

## Tech Stack

- Frontend: React 18, Vite, TypeScript, Tailwind, three + @react-three/fiber 8 + drei 9
- Web3: wagmi v2, viem, ConnectKit (injected wallet)
- Contracts: Solidity 0.8.28 + Foundry. `ChristmasShop` has a fixed 11-item catalog (ids 1-11) set in the constructor, mirrored in `src/game/data.ts` (`SHOP_ITEMS`). Owner can only withdraw collected USDC.
- Chain: Arc Testnet (5042002). USDC `0x3600000000000000000000000000000000000000` (6 decimals).

## Key Files

- `src/game/store.ts` game state + save slots (per wallet, localStorage); `src/game/rt.ts` mutable per-frame state; `src/game/logic.ts` movement, combat, quests, puzzles.
- `src/game/zones.ts` seeded zone layouts; `src/game/scene/*` 3D scenes; `src/game/audio.ts` procedural music.
- `src/chain/shop.ts` shop address (`VITE_SHOP_ADDRESS`) and ownership sync; `src/chain/feed.ts` USDC Transfer scanning, live polling and graph building.
- `src/ui/*` HUD, shop, panels.

## Notes

- Shop address is read from `VITE_SHOP_ADDRESS` in `.env` (restart the dev server after changing it).
- Feed networks live in `FEED_CHAINS` in `src/chain/feed.ts`: Arc Testnet and Arc mainnet (5042, read-only log queries approved by the user; no mainnet transactions). Both chains produce about 2 blocks per second.
- Deployed: ChristmasShop on Arc Testnet at 0xe60a262b88fa2dad993448cb2c011011cdb42361 (owner is the platform deployer wallet).
- Public Arc RPC rejected a 10000-block `eth_getLogs` range in testing and accepted 2000; the scanner chunks at 2000 and halves on error. Arc blocks arrive about 2 per second.
- Review notes: the shop contract had its catalog made immutable after review (owner could previously re-kind items).

## To Run

```bash
bun install
bun run dev
```

## Rewrite notes

- The game was rebuilt from a village/factory/castle layout into the garden theme. Save key is now `xmas-save-v2:<wallet|guest>`; old saves are ignored.
- Shop contract ids/prices are unchanged: ids 1-11 were re-skinned (7 ladybug, 8 rhino beetle, 9 dragonfly, 4-6 outfits).
- Zone content lives in `src/game/zones.ts`; quests, items and recipes in `src/game/data.ts`; all text in `src/i18n.ts`.
- Zones are authored at 60 half-size then scaled by K=6 in `src/game/zones.ts` (HALF=360); far props and nodes are hidden by `Culled` in `src/game/scene/props.tsx`. View presets live in `VIEW` in `src/game/rt.ts`.
- Activities: ring race and frost siege spots (`layout.spots`), chests (`form: 'chest'`), snowball ranged attack (X / right-click). Activity counters are saved in `activity`.
- Coins are in-game points only (never real USDC): a funded prize-pool contract would be needed for real payouts. Coins/pickups come from `layout.pickups` and are reset every time a zone is entered. The Arc mark lives in `src/game/arc.ts` (canvas texture for 3D) and `src/ui/ArcMark.tsx` (SVG).
- Side maps: attic (from lawn), orchard (from grove), cavern (from pond). Unlock rules are in `zoneUnlocked` in `src/game/store.ts`.
- Visual style: `mat()` in `src/game/scene/kit.ts` returns toon materials; the lawn start area is a village built by `addVillage` in `src/game/zones.ts` (props + background NPCs with ids starting `dc_`, which are not interactable). Santa is NPC `santa`.
- Deployed: SantaVault (ownerless USDC staking, 7-day reward streams, spirit counter) on Arc Testnet at 0x99497d9401d74fa8ef86c829146cfb15a66982c3, address read from `VITE_VAULT_ADDRESS`. Stake tiers 1/5/20 USDC give +25% pickup coins, +15 max HP and an aura per tier (`stakeTier` in the store, synced by `useVaultSync`).
