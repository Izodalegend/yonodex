// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

// Whitepaper Layer 8, Section 10.1: $TEFA Governance Token
contract YonodexToken is ERC20, ERC20Permit, Ownable {
    // 100,000,000 TEFA max supply
    uint256 public constant MAX_SUPPLY = 100_000_000 * 10**18;
    
    // Tracks minted tokens to enforce max supply
    uint256 public totalMinted;

    event Minted(address indexed to, uint256 amount);

    error MaxSupplyExceeded();

    constructor(address initialOwner) 
        ERC20("Yonodex Governance", "TEFA") 
        ERC20Permit("Yonodex Governance")
        Ownable(initialOwner) 
    {}

    /// @notice Mint new tokens. Restricted to the DAO/Timelock.
    function mint(address to, uint256 amount) external onlyOwner {
        if (totalMinted + amount > MAX_SUPPLY) revert MaxSupplyExceeded();
        totalMinted += amount;
        _mint(to, amount);
        emit Minted(to, amount);
    }
}