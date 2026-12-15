import { VaultPanel } from '@/ui/VaultPanel'
import { useEffect } from 'react'
import { useShopSync } from '@/chain/shop'
import { useVaultSync } from '@/chain/vault'
import { installInput } from '@/game/input'
import { useGame } from '@/game/store'
import { World } from '@/game/scene/World'
import { InventoryPanel, MapPanel } from '@/ui/Extra'
import { Hud } from '@/ui/Hud'
import { CoinStallPanel, CraftPanel, MenuPanel, QuestPanel } from '@/ui/Panels'
import { PlazaPanel } from '@/ui/PlazaPanel'
import { ShopPanel } from '@/ui/ShopPanel'
import { Title } from '@/ui/Title'

export default function App() {
  const { refetchOwned } = useShopSync()
  useVaultSync()
  const panel = useGame((s) => s.panel)
  const started = useGame((s) => s.started)
  useEffect(() => installInput(), [])
  return (
    <div className="fixed inset-0 overflow-hidden bg-[#bfe8ff] select-none">
      <World />
      <Title />
      <Hud />
      {started && panel === 'shop' && <ShopPanel refetchOwned={() => void refetchOwned()} />}
      {started && panel === 'craft' && <CraftPanel />}
      {started && panel === 'quests' && <QuestPanel />}
      {started && panel === 'menu' && <MenuPanel />}
      {started && panel === 'inventory' && <InventoryPanel />}
      {started && panel === 'coinshop' && <CoinStallPanel />}
      {started && panel === 'map' && <MapPanel />}
      {started && panel === 'vault' && <VaultPanel />}
      {started && panel === 'plaza' && <PlazaPanel />}
    </div>
  )
}
