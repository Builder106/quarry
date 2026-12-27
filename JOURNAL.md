# JOURNAL: Quarry

> random notes on decisions, pivots, bugs, and whatever else is worth remembering later.
> newest stuff at the top.

## 2026-12-27: added three-hop triangular routing #milestone

the Yul executor now accepts a 304-byte packed route for WETH → USDC → DAI → WETH style cycles. hop 1 sends its output to pool 2, hop 2 sends its output to pool 3, and only the final base token comes back to the executor for the balance and profit guard.

the old 220-byte two-hop format stays valid. the bot has matching direct and flashloan calldata builders, with explicit token0/token1 output slots because pair ordering can change between legs. kept the route-specific logic in the executor instead of adding a generic path abstraction while the project still targets V2-shaped pairs.

## 2026-10-22: turned the README banner into a hex dump of the real runtime #decision

old banner still had a stale "188 B runtime" chip from before the flashloan entry point grew `Executor.yul` to 492 B, plus generic chrome. `assets/generate-banner.py` now renders all 492 bytes straight from the forge artifact as a hex dump (highlighting `CALL`/`STATICCALL` in gold and the shared `REVERT` in red), with outlined glyphs so GitHub doesn't fall back to Helvetica.

## 2026-08-07: wrote MEV engineering spec and audited gas ceilings #milestone

documented the closed-form optimal input equation, Yul pair-to-pair swaps, and raw calldata unpacking in `docs/MEV_ENGINEERING.md` (~111k gas baseline vs 130k ceiling).

## 2026-06-13: untangled the three-way gas gate contradiction #incident

test audit caught our gas docs contradicting themselves three ways: `CONTRIBUTING` claimed "<130k, ~111k baseline on real pools", the fork test comment said "strict 35k gate" and "150-200k real two-hop", and the actual assertion was `assertLt(gasUsed, 250_000)` on a `vm.skip`-ped test!

ran `test_TwoHopRoundTrip_AgainstRealPools` against a publicnode HEAD fork and got 110,957 gas (~111k), proving `CONTRIBUTING` was right and the comment was stale. tightened the fork check from 250k down to 130k.

## 2026-06-13: unified site favicon, OG banners, and added Vitest for DepthMeter #decision #milestone

recolored the quarry-pit hexagon favicon and 1200x420 PNG banners to match the Core Sample palette (PNG `og:image` since Twitter/Slack/Discord ignore SVGs), and added Vitest + Testing Library tests for `DepthMeter`'s scroll-depth mapping.

## 2026-05-27: redesigned the site as "The Core Sample" and set canonical URL #decision #milestone

swapped the generic dark-slate/yellow page for a vertical geological drilling log (left depth meter in metres, right stratigraphic SVG column, Big Shoulders Display + IBM Plex Sans + JetBrains Mono, `#14110d` base and `#d4923a` ore-gold).

moved the site from Vercel's auto-suffix `quarry-pied.vercel.app` to `quarry-mev.vercel.app` using `vercel domains add` (on team plans, `vercel alias set` alone hits deployment-protection 401s!). also caught `vercel link` defaulting to the `sankofa-forge` team scope instead of `builder106`.

## 2026-05-27: added historical-arb replay script and published repo #milestone

wrote `bot/scripts/historical-replay.ts` (`bun run replay`) to test `getOptimalInput` against UniV2 + Sushi WETH/USDC reserves at any forked block, either executing an Aave flashloan arb or printing a clean fee/slippage gap diagnostic (at block 25189150, 0.060% gap vs 0.60% fees). published Quarry to `github.com/Builder106/quarry` with 15s Forge/Bun CI.

## 2026-05-27: V3 Aave V3 flashloan executor (inventory-free) #milestone #incident

added `executeOperation(...)` (`0x1b11d0ff`) to `Executor.yul` so the bot runs inventory-free via Aave V3 `flashLoanSimple` (runtime grew from 188 to 492 bytes; Solidity equivalent would easily clear 1.5 KB). demo borrowed 5.301 WETH on forked mainnet, realized 0.5580 WETH net profit (99.89% of predicted, 266,694 gas including Aave's overhead).

two annoying 30-min debug bugs along the way:
1. typed `0x920f5c84` instead of `0x1b11d0ff` for `executeOperation` from memory, causing the switch to fall through and revert at 60 gas :/ always compute 4-byte selectors with `keccak256`.
2. mistyped the Aave V3 Pool address (`Ce` vs `Ca` at char 3), and calling a no-code EVM address with calldata returns "success" at 29k gas instead of reverting! always check `eth_getCode` before hardcoding addresses.

## 2026-05-27: end-to-end anvil demo and Uniswap V2 K-invariant slack #milestone #incident

wired `bot/scripts/demo.ts` end to end against an anvil mainnet fork: realized 0.5563 WETH vs 0.5569 predicted (99.89% accuracy, 147,008 gas).

first run reverted with `UniswapV2: K` on leg 1 because router rounding left post-victim reserves off by 1-2 wei right on the floor boundary. added a 1 bp `safetyBps` margin to `buildExecutorCalldata`. also switched the synthetic victim whale from Binance 14 (only 44k USDC left at HEAD) to Circle's reserve (`0x55FE...44B8`), and added explicit receipt checks after every impersonated tx.

## 2026-05-27: built Flashbots bundle assembly, gas gate, and back-run scoring #milestone

completed the off-chain pipeline: `pairs.ts` (CREATE2 derivation), `reserves.ts` (single Multicall3), `score.ts` (back-run simulation applying `getAmountOut` to victim reserves before `quoteOptimalArb`, skipping Uniswap V3 routers for now), `gas.ts` (12s cached `gasPrice * 150_000n` gate for WETH bases), `bundle.ts` (220-byte packed calldata + `eth_sendBundle`/`eth_callBundle`), and `sign.ts` (EIP-1559).

two viem quirks noted: `encodePacked` rejects fake mixed-case test addresses unless all-lowercase (no checksum claim), and `parseTransaction` returns `value: undefined` instead of `0n` for zero-value txs.

## 2026-05-27: fixed two reserve bugs in getOptimalInput and got V3 fork gas to 110,780 #incident #milestone

first `getOptimalInput` draft had `R1in * R2out` instead of `R1in * R2in` in the numerator and `R2out` in the denominator (mixing reserve units!). added the derivation sketch in the `amm.ts` docblock so nobody drifts it again.

`ExecutorFork.t.sol` hit 110,780 gas on real mainnet UniV2/Sushi WETH-USDC pools (~6k Yul opcodes vs ~104k pool swaps; Solidity would be ~160-210k). free public RPCs drop connections or lack archival state past ~128 blocks, so fork tests default to HEAD unless `FORK_BLOCK` is set.

## 2026-05-27: V2 and V1 Yul executors (153 B -> 188 B) #milestone

built V1 (`153 B` runtime, 136-byte packed calldata read via `calldataload + shr(96, ...)` with `balanceOf` underflow/profit guard) and V2 (`188 B` runtime, 220-byte calldata). hop 1 sends output directly to `pool2` (`to=pool2`) saving an intermediate ERC20 transfer (~25k gas), and hop 2 reuses hop 1's memory layout (only 35 bytes of extra bytecode for the second swap!).

## 2026-05-27: Foundry Yul snags and project kickoff #decision #incident

kicked off Quarry (`contracts/` Foundry+Yul + `bot/` Bun+TS, kept separate without monorepo workspace glue) because gas is the real constraint in MEV and raw Yul squeezes every opcode :D

three Foundry/Yul toolchain snags right out of the gate: had to install Foundry via Homebrew (`foundryup` curl-pipe was blocked), `vm.getCode` crashes on pure-Yul artifacts because `abi` is `null` (read `.bytecode.object` from the JSON artifact with `vm.readFile` instead), and Foundry 1.7's `solar` linter errors on `.yul` `object` syntax (`lint_on_build = false` keeps builds passing, tho the stderr warning still prints).
