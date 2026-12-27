// Quarry MEV arbitrage executor: bare-metal Yul.
//
// Supports Aave V3 `executeOperation` flashloan entry points and direct
// V2 swap executions. Dispatch is determined by the 4-byte selector:
// 0x1b11d0ff routes to executeOperation, and all other 220-byte or 304-byte
// payloads route to the direct swap path.
//
// Packed calldata layout (220 bytes):
//   bytes   0..20  : address pool1
//   bytes  20..40  : address pool2
//   bytes  40..72  : uint256 amount0Out for pool1
//   bytes  72..104 : uint256 amount1Out for pool1
//   bytes 104..136 : uint256 amount0Out for pool2
//   bytes 136..168 : uint256 amount1Out for pool2
//   bytes 168..188 : address tokenIn (equals asset on flashloan path)
//   bytes 188..220 : uint256 minProfit
//
// Three-hop packed calldata layout (304 bytes):
//   bytes   0..20  : address pool1
//   bytes  20..40  : address pool2
//   bytes  40..60  : address pool3
//   bytes  60..92  : uint256 amount0Out for pool1
//   bytes  92..124 : uint256 amount1Out for pool1
//   bytes 124..156 : uint256 amount0Out for pool2
//   bytes 156..188 : uint256 amount1Out for pool2
//   bytes 188..220 : uint256 amount0Out for pool3
//   bytes 220..252 : uint256 amount1Out for pool3
//   bytes 252..272 : address tokenIn
//   bytes 272..304 : uint256 minProfit
//
// On the flashloan path, the params argument carries this 220-byte payload
// extracted from calldata[196..416].
//
// Storage:
//   slot 0 : address owner

object "QuarryExecutor" {
    code {
        sstore(0, caller())
        let size := datasize("runtime")
        datacopy(0, dataoffset("runtime"), size)
        return(0, size)
    }

    object "runtime" {
        code {
            let sel := shr(224, calldataload(0))

            switch sel
            case 0x1b11d0ff {
                // Aave V3 executeOperation entry point
                // executeOperation(address asset, uint256 amount,
                //                  uint256 premium, address initiator,
                //                  bytes params)

                // Caller must be the Aave V3 mainnet pool.
                if iszero(eq(caller(), 0x87870bca3f3fd6335c3f4ce8392d69350b4fa4e2)) {
                    revert(0, 0)
                }
                // Initiator must be the owner (original caller of flashLoanSimple).
                if iszero(eq(calldataload(100), sload(0))) { revert(0, 0) }

                let asset := calldataload(4)
                let amount := calldataload(36)
                let premium := calldataload(68)

                // The dynamic bytes length is at offset 164 and its packed
                // content starts at offset 196. Both two-hop and three-hop
                // payloads use the same callback entry point.
                let paramsSize := calldataload(164)
                let pool1
                let pool2
                let pool3
                let a0p1
                let a1p1
                let a0p2
                let a1p2
                let a0p3
                let a1p3
                let tokenIn
                let minProfit

                switch paramsSize
                case 220 {
                    pool1 := shr(96, calldataload(196))
                    pool2 := shr(96, calldataload(216))
                    a0p1 := calldataload(236)
                    a1p1 := calldataload(268)
                    a0p2 := calldataload(300)
                    a1p2 := calldataload(332)
                    tokenIn := shr(96, calldataload(364))
                    minProfit := calldataload(384)
                }
                case 304 {
                    pool1 := shr(96, calldataload(196))
                    pool2 := shr(96, calldataload(216))
                    pool3 := shr(96, calldataload(236))
                    a0p1 := calldataload(256)
                    a1p1 := calldataload(288)
                    a0p2 := calldataload(320)
                    a1p2 := calldataload(352)
                    a0p3 := calldataload(384)
                    a1p3 := calldataload(416)
                    tokenIn := shr(96, calldataload(448))
                    minProfit := calldataload(468)
                }
                default { revert(0, 0) }

                if iszero(eq(tokenIn, asset)) { revert(0, 0) }

                let balanceBefore := erc20BalanceOf(asset, address())

                erc20Transfer(asset, pool1, amount)

                switch paramsSize
                case 220 { runSwaps(pool1, pool2, a0p1, a1p1, a0p2, a1p2) }
                case 304 {
                    runTriangularSwaps(
                        pool1,
                        pool2,
                        pool3,
                        a0p1,
                        a1p1,
                        a0p2,
                        a1p2,
                        a0p3,
                        a1p3
                    )
                }

                let balanceAfter := erc20BalanceOf(asset, address())
                if lt(balanceAfter, balanceBefore) { revert(0, 0) }
                let netGain := sub(balanceAfter, balanceBefore)

                if lt(netGain, add(premium, minProfit)) { revert(0, 0) }

                // Approve Aave to pull back amount + premium.
                erc20Approve(asset, 0x87870bca3f3fd6335c3f4ce8392d69350b4fa4e2, add(amount, premium))

                mstore(0x00, 1)
                return(0x00, 0x20)
            }
            default {
                // Direct swap entry point
                let size := calldatasize()
                if iszero(or(eq(size, 220), eq(size, 304))) { revert(0, 0) }
                if iszero(eq(caller(), sload(0))) { revert(0, 0) }

                let pool1
                let pool2
                let pool3
                let a0p1
                let a1p1
                let a0p2
                let a1p2
                let a0p3
                let a1p3
                let tokenIn
                let minProfit

                switch size
                case 220 {
                    pool1 := shr(96, calldataload(0))
                    pool2 := shr(96, calldataload(20))
                    a0p1 := calldataload(40)
                    a1p1 := calldataload(72)
                    a0p2 := calldataload(104)
                    a1p2 := calldataload(136)
                    tokenIn := shr(96, calldataload(168))
                    minProfit := calldataload(188)
                }
                case 304 {
                    pool1 := shr(96, calldataload(0))
                    pool2 := shr(96, calldataload(20))
                    pool3 := shr(96, calldataload(40))
                    a0p1 := calldataload(60)
                    a1p1 := calldataload(92)
                    a0p2 := calldataload(124)
                    a1p2 := calldataload(156)
                    a0p3 := calldataload(188)
                    a1p3 := calldataload(220)
                    tokenIn := shr(96, calldataload(252))
                    minProfit := calldataload(272)
                }

                let balanceBefore := erc20BalanceOf(tokenIn, address())

                switch size
                case 220 { runSwaps(pool1, pool2, a0p1, a1p1, a0p2, a1p2) }
                case 304 {
                    runTriangularSwaps(
                        pool1,
                        pool2,
                        pool3,
                        a0p1,
                        a1p1,
                        a0p2,
                        a1p2,
                        a0p3,
                        a1p3
                    )
                }

                let balanceAfter := erc20BalanceOf(tokenIn, address())
                if lt(balanceAfter, balanceBefore) { revert(0, 0) }
                let profit := sub(balanceAfter, balanceBefore)
                if lt(profit, minProfit) { revert(0, 0) }

                mstore(0x00, profit)
                return(0x00, 0x20)
            }

            // ERC20.balanceOf(account) selector = 0x70a08231
            function erc20BalanceOf(token, account) -> bal {
                mstore(0x00, 0x70a0823100000000000000000000000000000000000000000000000000000000)
                mstore(0x04, account)
                if iszero(staticcall(gas(), token, 0x00, 0x24, 0x40, 0x20)) { revert(0, 0) }
                bal := mload(0x40)
            }

            // ERC20.transfer(to, amount) selector = 0xa9059cbb
            function erc20Transfer(token, to, amount) {
                mstore(0x00, 0xa9059cbb00000000000000000000000000000000000000000000000000000000)
                mstore(0x04, to)
                mstore(0x24, amount)
                if iszero(call(gas(), token, 0, 0x00, 0x44, 0x00, 0x00)) { revert(0, 0) }
            }

            // ERC20.approve(spender, amount) selector = 0x095ea7b3
            function erc20Approve(token, spender, amount) {
                mstore(0x00, 0x095ea7b300000000000000000000000000000000000000000000000000000000)
                mstore(0x04, spender)
                mstore(0x24, amount)
                if iszero(call(gas(), token, 0, 0x00, 0x44, 0x00, 0x00)) { revert(0, 0) }
            }

            // Uniswap V2 IUniswapV2Pair.swap selector = 0x022c0d9f.
            // Calldata layout: selector + amount0Out + amount1Out + to + 0x80 + 0x00 (empty bytes).
            // Total: 0xa4 (164) bytes. Inter-hop optimization: between hop 1 and hop 2,
            // selector / 0x80 offset / 0x00 length stay valid in memory, only
            // amounts and recipient change.
            function runSwaps(pool1, pool2, a0p1, a1p1, a0p2, a1p2) {
                mstore(0x00, 0x022c0d9f00000000000000000000000000000000000000000000000000000000)
                mstore(0x04, a0p1)
                mstore(0x24, a1p1)
                mstore(0x44, pool2)
                mstore(0x64, 0x80)
                mstore(0x84, 0x00)
                if iszero(call(gas(), pool1, 0, 0x00, 0xa4, 0x00, 0x00)) { revert(0, 0) }

                mstore(0x04, a0p2)
                mstore(0x24, a1p2)
                mstore(0x44, address())
                if iszero(call(gas(), pool2, 0, 0x00, 0xa4, 0x00, 0x00)) { revert(0, 0) }
            }

            // Three-hop triangular route. Each intermediate output is sent
            // directly to the next pair, so only the final base token returns
            // to the executor.
            function runTriangularSwaps(
                pool1,
                pool2,
                pool3,
                a0p1,
                a1p1,
                a0p2,
                a1p2,
                a0p3,
                a1p3
            ) {
                mstore(0x00, 0x022c0d9f00000000000000000000000000000000000000000000000000000000)
                mstore(0x04, a0p1)
                mstore(0x24, a1p1)
                mstore(0x44, pool2)
                mstore(0x64, 0x80)
                mstore(0x84, 0x00)
                if iszero(call(gas(), pool1, 0, 0x00, 0xa4, 0x00, 0x00)) { revert(0, 0) }

                mstore(0x04, a0p2)
                mstore(0x24, a1p2)
                mstore(0x44, pool3)
                if iszero(call(gas(), pool2, 0, 0x00, 0xa4, 0x00, 0x00)) { revert(0, 0) }

                mstore(0x04, a0p3)
                mstore(0x24, a1p3)
                mstore(0x44, address())
                if iszero(call(gas(), pool3, 0, 0x00, 0xa4, 0x00, 0x00)) { revert(0, 0) }
            }
        }
    }
}
