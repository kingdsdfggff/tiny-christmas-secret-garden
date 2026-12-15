// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title ChristmasShop
/// @notice USDC-only shop recording non-transferable game inventory and lifetime spending.
/// @dev Prices use six-decimal USDC units. Supply the canonical Arc USDC address at deployment.
///      No native-currency payment entry point or arbitrary-token rescue is provided.
contract ChristmasShop is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    enum Kind { TOOL, WEAPON, OUTFIT, MOUNT, CONSUMABLE }

    struct Item {
        uint128 price;
        Kind kind;
        bool active;
    }

    IERC20 public immutable usdc;
    uint256 public itemCount;
    mapping(uint256 => Item) private _items;
    mapping(address => mapping(uint256 => uint256)) public owned;
    mapping(address => uint256) public totalSpent;

    error ZeroAddress();
    error UnknownItem(uint256 itemId);
    error InactiveItem(uint256 itemId);
    error ZeroQuantity();
    error QuantityTooLarge(uint256 quantity);
    error NonStackableQuantity(uint256 itemId);
    error AlreadyOwned(uint256 itemId);
    error TooManyIds(uint256 length);

    event Purchased(address indexed buyer, uint256 indexed itemId, uint256 quantity, uint256 paid);
    event ItemSet(uint256 indexed itemId, uint128 price, Kind kind, bool active);
    event Withdrawn(address indexed to, uint256 amount);

    /// @dev The catalog is fixed at construction and can never be edited afterwards.
    /// @param initialOwner Account authorized to withdraw collected USDC.
    /// @param usdc_ Six-decimal USDC contract; Arc Testnet uses 0x3600000000000000000000000000000000000000.
    constructor(address initialOwner, address usdc_) Ownable(initialOwner) {
        if (usdc_ == address(0)) revert ZeroAddress();
        usdc = IERC20(usdc_);
        _setItem(1, 500_000, Kind.TOOL, true); // Frost Axe
        _setItem(2, 750_000, Kind.WEAPON, true); // Candy Cane Blade
        _setItem(3, 600_000, Kind.TOOL, true); // Aurora Lantern
        _setItem(4, 250_000, Kind.OUTFIT, true); // Elf Hat
        _setItem(5, 250_000, Kind.OUTFIT, true); // Snowman Scarf
        _setItem(6, 400_000, Kind.OUTFIT, true); // Golden Star Cape
        _setItem(7, 1_000_000, Kind.MOUNT, true); // Reindeer Comet
        _setItem(8, 1_500_000, Kind.MOUNT, true); // Santa Sleigh
        _setItem(9, 2_000_000, Kind.MOUNT, true); // Magic Balloon
        _setItem(10, 100_000, Kind.CONSUMABLE, true); // Cocoa Potion
        _setItem(11, 200_000, Kind.CONSUMABLE, true); // Material Bundle
    }

    /// @notice Purchase an active item using an existing USDC allowance to this shop.
    /// @dev Only consumables stack. Counts record purchases; no consumption mechanism exists.
    /// @param itemId Catalog ID, starting at one.
    /// @param quantity Units to buy, from one to 100 (exactly one for non-consumables).
    function buy(uint256 itemId, uint256 quantity) external nonReentrant {
        Item memory item = getItem(itemId);
        if (!item.active) revert InactiveItem(itemId);
        if (quantity == 0) revert ZeroQuantity();
        if (quantity > 100) revert QuantityTooLarge(quantity);
        if (item.kind != Kind.CONSUMABLE) {
            if (quantity != 1) revert NonStackableQuantity(itemId);
            if (owned[msg.sender][itemId] != 0) revert AlreadyOwned(itemId);
        }

        uint256 paid = uint256(item.price) * quantity;
        owned[msg.sender][itemId] += quantity;
        totalSpent[msg.sender] += paid;
        usdc.safeTransferFrom(msg.sender, address(this), paid);
        emit Purchased(msg.sender, itemId, quantity, paid);
    }

    /// @notice Return inventory counts in the supplied ID order; unknown IDs have zero counts.
    /// @param user Inventory owner.
    /// @param ids Up to 64 catalog IDs.
    /// @return counts Purchased quantities corresponding to ids.
    function ownedOf(address user, uint256[] calldata ids) external view returns (uint256[] memory counts) {
        uint256 length = ids.length;
        if (length > 64) revert TooManyIds(length);
        counts = new uint256[](length);
        for (uint256 i; i < length; ++i) {
            counts[i] = owned[user][ids[i]];
        }
    }

    /// @notice Return a catalog entry, reverting for IDs outside the catalog.
    function getItem(uint256 itemId) public view returns (Item memory) {
        if (itemId == 0 || itemId > itemCount) revert UnknownItem(itemId);
        return _items[itemId];
    }

    /// @notice Return a user's lifetime purchase spending in six-decimal USDC units.
    function spent(address user) external view returns (uint256) {
        return totalSpent[user];
    }

    /// @notice Transfer shop-held USDC to a nonzero recipient; no other asset can be withdrawn.
    /// @dev Direct USDC transfers are indistinguishable from purchase proceeds and also withdrawable.
    function withdraw(address to, uint256 amount) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        usdc.safeTransfer(to, amount);
        emit Withdrawn(to, amount);
    }

    function _setItem(uint256 id, uint128 price, Kind kind, bool active) private {
        if (id > itemCount) itemCount = id;
        _items[id] = Item(price, kind, active);
        emit ItemSet(id, price, kind, active);
    }
}
