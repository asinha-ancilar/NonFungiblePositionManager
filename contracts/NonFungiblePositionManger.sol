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

        uint128 tokensOwed0;
        uint128 tokensOwed1;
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

        /// @notice approve the pool
        IERC20(params.token0).approve(params.pool,params.amount0Max);
        IERC20(params.token1).approve(params.pool,params.amount1Max);

        /// @notice minting liquidity to pool
        IUniswapV3Pool(params.pool).mint(
            address(this),
            params.tickLower,
            params.tickUpper,
            params.liquidity,
            abi.encode(params.token0, params.token1)
        );

        tokenId = ++nextTokenId;
        positions[tokenId] = Position({
            pool: params.pool,
            token0: params.token0,
            token1: params.token1,
            tickLower: params.tickLower,
            tickUpper: params.tickUpper,
            liquidity: params.liquidity,
            tokensOwed0: 0,
            tokensOwed1: 0
        });

        /// @notice ERC-721 minting
        _mint(msg.sender, tokenId);
    }

    function uniswapV3MintCallback(
        uint256 amount0Owed,
        uint256 amount1Owed,
        bytes calldata data
    ) external override {
        (address token0, address token1) =
            abi.decode(data, (address, address));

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

        (uint256 amount0, uint256 amount1) = IUniswapV3Pool(p.pool).burn(p.tickLower,p.tickUpper,liquidityDelta);
        p.tokensOwed0 += uint128(amount0);
        p.tokensOwed1 += uint128(amount1);

        p.liquidity -= liquidityDelta;
    }

    /// @notice provider collecting tokens owed by market maker
    function collect(uint256 tokenId) external nonReentrant {
        require(ownerOf(tokenId) == msg.sender);
        Position storage p = positions[tokenId];
        (uint128 amount0, uint128 amount1) = IUniswapV3Pool(p.pool).collect(
            msg.sender,
            p.tickLower,
            p.tickUpper,
            type(uint128).max,
            type(uint128).max
        );
        p.tokensOwed0 = 0;
        p.tokensOwed1 = 0;
    }

    function getPositionDetails(uint256 tokenId) external
        view
        returns
        (
            address pool,
            int24 tickLower,
            int24 tickUpper,
            uint128 liquidity,
            uint128 tokensOwed0,
            uint128 tokensOwed1
        )
    {
        Position storage p = positions[tokenId];
        return (
            p.pool,
            p.tickLower,
            p.tickUpper,
            p.liquidity,
            p.tokensOwed0,
            p.tokensOwed1
        );
    }

    function burn(uint256 tokenId) external {
        require(ownerOf(tokenId) == msg.sender);
        delete positions[tokenId];
        _burn(tokenId);
    }
}