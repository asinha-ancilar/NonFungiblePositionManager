// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

import "@uniswap/v3-core/contracts/interfaces/IUniswapV3Pool.sol";
import "@uniswap/v3-core/contracts/interfaces/callback/IUniswapV3MintCallback.sol";

contract NonFungiblePositionManager is ERC721,IUniswapV3MintCallback,ReentrancyGuard{

    /// @dev this keeps track of what will be the id of next nft position minted 
    uint256 public nextTokenId;

    constructor() ERC721("LP Position", "LP") {}

    struct Position {
        address pool;
        
        address token0;
        address token1;
        
        int24 tickLower;
        int24 tickUpper;

        uint128 liquidity;
    }

    mapping(uint256 => Position) public positions;

    /// @dev original `Uniswap v3 INonfungiblePositionManager contract used `amountDesired` and `amountMin` for better control and to support refunds
    /// @dev here we are using amount0Max and amount1Max for simpler implementation
    struct MintParams {
        address pool;

        address token0;
        address token1;

        int24 tickLower;
        int24 tickUpper;

        uint128 liquidity;

        uint256 amount0Max;
        uint256 amount1Max;
    }

    function mint(MintParams calldata params) 
        external 
        nonReentrant 
        returns(uint256 tokenId)
    {
        /// @notice transfer tokens to the pool
        IERC20(params.token0).transferFrom(msg.sender,address(this),params.amount0Max);
        IERC20(params.token1).transferFrom(msg.sender,address(this),params.amount1Max);

        /// @notice minting liquidity to pool
        (uint256 amount0Used, uint256 amount1Used) = IUniswapV3Pool(params.pool).mint(
            address(this),
            params.tickLower,
            params.tickUpper,
            params.liquidity,
            abi.encode(params.token0, params.token1,params.pool)
        );

        if (params.amount0Max > amount0Used){
            IERC20(params.token0).transfer(msg.sender,params.amount0Max - amount0Used);
        }

        if (params.amount1Max > amount1Used){
            IERC20(params.token1).transfer(msg.sender,params.amount1Max - amount1Used);
        }

        tokenId = ++nextTokenId;

        positions[tokenId] = Position({
            pool: params.pool,
            token0: params.token0,
            token1: params.token1,
            tickLower: params.tickLower,
            tickUpper: params.tickUpper,
            liquidity: params.liquidity
        });

        /// @notice ERC-721 minting
        _mint(msg.sender, tokenId);
    }

    function uniswapV3MintCallback(
        uint256 amount0Owed,
        uint256 amount1Owed,
        bytes calldata data
    ) external override {
        (address token0, address token1, address pool) =
            abi.decode(data, (address, address, address));
        
        require(msg.sender ==  pool, "not pool");

        if (amount0Owed > 0)
            IERC20(token0).transfer(msg.sender, amount0Owed);

        if (amount1Owed > 0)
            IERC20(token1).transfer(msg.sender, amount1Owed);
    }

    function increaseLiquidity (
        uint256 tokenId,
        uint128 liquidityDelta
    ) external nonReentrant {
        require(ownerOf(tokenId) == msg.sender);

        Position storage p = positions[tokenId];

        IUniswapV3Pool(p.pool).mint(
            address(this),
            p.tickLower,
            p.tickUpper,
            liquidityDelta,
            abi.encode(p.token0, p.token1)
        );
        p.liquidity += liquidityDelta;
    }

    function decreaseLiquidity(
        uint256 tokenId,
        uint128 liquidityDelta
    ) external nonReentrant {
        require(ownerOf(tokenId) == msg.sender);

        Position storage p = positions[tokenId];

        IUniswapV3Pool(p.pool).burn(p.tickLower,p.tickUpper,liquidityDelta);

        p.liquidity -= liquidityDelta;
    }

    /// @notice provider collecting tokens owed by market maker
    function collect(uint256 tokenId) external nonReentrant {
        require(ownerOf(tokenId) == msg.sender);
        Position storage p = positions[tokenId];
        IUniswapV3Pool(p.pool).collect(
            msg.sender,
            p.tickLower,
            p.tickUpper,
            type(uint128).max,
            type(uint128).max
        );
    }

    function getPositionDetails(uint256 tokenId) external
        view
        returns
        (
            address pool,
            int24 tickLower,
            int24 tickUpper,
            uint128 liquidity
        )
    {
        Position storage p = positions[tokenId];
        return (
            p.pool,
            p.tickLower,
            p.tickUpper,
            p.liquidity
        );
    }

    function burn(uint256 tokenId) external {
        require(ownerOf(tokenId) == msg.sender);
        Position storage p = positions[tokenId];
        require(p.liquidity == 0, "liquidity not removed");
        delete positions[tokenId];
        _burn(tokenId);
    }
}