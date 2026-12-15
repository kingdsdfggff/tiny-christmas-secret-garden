# Tiny Christmas: The Secret Garden

A 3D Christmas adventure about a girl who is bitten by a frost-fly and shrinks to bug size in her snowy garden. Buy gear with USDC on Arc Testnet, and visit the Gift Plaza where live USDC transfers fly between elves as presents.
Play: https://silver-tiramisu-a01af4.netlify.app
Built with [Arc Studio](https://studio.arc.io)

## What you can do

- Flat, bright cartoon look inspired by a Christmas village illustration: toon shading, pastel hills and wind turbines, painted-sky gradient, a snowy village square with a fountain, colorful houses, candy lamp posts, a gingerbread house and a teal Christmas tree.
- Santa Claus lives in the village square (talk to him for a gift of coins), with elves, a yeti, penguins, a gingerbread man and his reindeer and sleigh.
- Santa's Vault (key T): stake USDC on Arc Testnet, withdraw any time, share an open reward pool and earn in-game perks (more coins, more health, an aura) by tier.
- Four chapters: Frosted Lawn, Candy Mushroom Grove, Frozen Dew Pond and Starlight Ruins, plus a Sky Ruins bonus.
- Free third-person camera: WASD move, drag the mouse to look, scroll to zoom, Space jump, click or F attack, E interact, I backpack, M map, P photo mode (saves a PNG), G Gift Plaza.
- Wide view: three view-distance presets (Normal, Wide, Max) in the menu, with a much farther fog and zoom range, and huge zones (about 720 units across, several minutes to cross on foot).
- Three optional side maps (Toy Attic, Peppermint Orchard, Crystal Cavern), each with its own art, enemies, races, sieges and chests.
- USDC coins: gold coins printed with the Arc logo are scattered everywhere. They are in-game points (not withdrawable USDC) spent at the Coin Stall on potions, boosts and Arc badge / banner cosmetics. Arc signs, gift boxes, toy blocks, drums and chests also carry the Arc logo.
- Pickups: hearts, speed berries, coin magnets and stars.
- Extra activities: ring races, frost siege waves, golden parkour chests on high platforms, and a ranged snowball (X or right-click).
- Gather twigs, frost shards, sugar and star dust, craft weapons and a shield, solve puzzles and defeat two bosses.
- Rescue insect allies (ladybug, rhino beetle, dragonfly) who fight beside you.
- Buy tools, weapons, outfits, mounts (ladybug, rhino beetle, dragonfly) and consumables in the shop. Every purchase is paid in USDC.
- Gift Plaza: a Christmas village square where live USDC transfers fly between elves as gifts (Arc Testnet or read-only Arc mainnet), or enter any address to see its transfer network.
- Switch between English and Chinese at any time. The choice is remembered.

## Tech stack

React 18, Vite, TypeScript, Tailwind CSS, three.js with React Three Fiber, wagmi, viem, ConnectKit, Solidity (Foundry).

## Development

Prerequisites: [Bun](https://bun.sh), and Foundry if you want to build the contract.

```bash
bun install
bun run dev
```

Other scripts: `bun run build` is not defined, use `bunx vite build`; `bun run check` runs lint and typecheck; `bun run contracts:build` and `bun run contracts:test` build and test the shop contract.

### Environment variables

- `VITE_SHOP_ADDRESS`: address of the deployed `ChristmasShop` contract on Arc Testnet. Without it the shop is read-only.
- `VITE_VAULT_ADDRESS`: address of the deployed `SantaVault` staking contract on Arc Testnet. Without it staking is disabled.
- `RPC_PROXY_BASE_URL`, `RPC_PROXY_TOKEN`, `RPC_PROXY_CHAINS`: provisioned by Arc Studio, optional elsewhere. The app itself uses public RPC.

### Wallet and funds

Connect a wallet on Arc Testnet. Get testnet USDC from [faucet.circle.com](https://faucet.circle.com). Gas on Arc is paid in USDC.
