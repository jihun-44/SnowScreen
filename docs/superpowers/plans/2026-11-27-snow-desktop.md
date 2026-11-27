# 눈 오는 화면 (SnowScreen) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 맥 화면에 눈이 내리고, 열린 창 위에 얇게 쌓이고, 창을 움직이면 흘러내리는 가벼운 메뉴 막대 앱.

**Architecture:** `SnowCore`(화면 코드 없는 눈 계산과 창 목록 처리) → `SnowRender`(Metal 그리기) → `SnowScreen`(투명 창, 메뉴, 입력). 눈 계산의 기준 구현은 시안 HTML의 JavaScript이고, 이를 Swift로 옮긴다.

**Tech Stack:** Swift 6.4, SwiftPM, Swift Testing, AppKit, Metal. 외부 라이브러리 없음. Xcode 없이 Command Line Tools만 사용.

**Spec:** `docs/superpowers/specs/2026-11-27-snow-desktop-design.md`
**Reference:** `docs/superpowers/specs/2026-11-27-snow-desktop-reference.html` (이하 "시안". 함수 이름으로 가리킨다)

## Global Constraints

- `platforms: [.macOS(.v14)]`. 대상은 이 맥(macOS 26.7.1, Apple M4).
- `metal` 컴파일러가 없다. 셰이더는 Swift 문자열로 두고 `makeLibrary(source:options:)`로 실행 중에 컴파일한다 (이 맥에서 동작 확인).
- 점검은 `swift test` (Swift Testing, 이 맥에서 동작 확인).
- 권한 창이 뜨면 안 된다. 창 제목·내용을 읽지 않고, 화면 기록·손쉬운 사용 API를 쓰지 않는다.
- 좌표는 pt, 원점은 주 화면 왼쪽 위, y는 아래로. 시안 1px = 1pt.
- 수치: `COL=2, G=700, MAXP=7000, SLIP=5000, FLING=24000, LIFT=12000, FRICTION=900, MAXSLIDE=200, DEPTH=12, FRONT_Z=0.815`, 프레임 `dt`는 `0.001...0.033`으로 자른다.
- 옮기지 않는 것: 시안의 `floor`, `floorMode`, `melt`, `heap`, 가짜 창과 마우스 끌기 코드.
- Snowbank의 코드, 그림, 이름을 가져오지 않는다.
- CPU 10% 이하(코어 1개 = 100%), 메모리 100MB 이하.

## Review Focus

1. 창이 30개 이상 열림 → CPU 목표 안에서 돈다. (Task 7)
2. 잠자기·잠금·긴 멈춤 뒤에 창 위치가 달라짐 → 눈사태 없이 이어진다. (Task 4)
3. 화면 해상도·주 화면 변경 → 새 크기에 맞춰 눈을 다시 시작하고 죽지 않는다. (Task 6)
4. 화면 밖에 걸치거나 좌표가 음수인 창 → 죽지 않고 보이는 부분만 눈을 받는다. (Task 4)
5. 아주 좁은 창, 크기 변경 중 너비가 급변하는 창 → 배열 범위 오류 없음. (Task 1, 4)

## 파일 구조

```
Package.swift
Sources/SnowCore/   Geometry.swift  Random.swift  Pile.swift  World.swift
                    WindowMotion.swift  Flakes.swift  Clearing.swift  WindowSync.swift
Sources/SnowRender/ Renderer.swift  Shaders.swift  SpriteAtlas.swift
Sources/SnowScreen/ main.swift  AppController.swift  OverlayView.swift
Tests/SnowCoreTests/    PileTests  MotionTests  FlakeTests  SyncTests  ClearingTests
Tests/SnowRenderTests/  MaskTests
scripts/make-app.sh
```

---

### Task 1: 패키지와 눈 더미

**Files:** Create `Package.swift`, `.gitignore`, `Sources/SnowCore/{Geometry,Random,Pile}.swift`, `Tests/SnowCoreTests/PileTests.swift`

**Interfaces (Produces):**
```swift
public struct Rect: Equatable, Sendable { public var x, y, w, h: Float }
public struct SplitMix64: RandomNumberGenerator, Sendable { public init(seed: UInt64) }
public struct Pile: Sendable {
  public static let column: Float                      // 2
  public internal(set) var h: [Float]
  public private(set) var cap: [Float]
  public init(width: Float, depth: Float, rng: inout SplitMix64)   // 시안 surface(…, taper: true)
  public var mass: Float { get }
  mutating func deposit(column: Int)                   // 시안 deposit
  mutating func slump(from: Int, to: Int, passes: Int) // 시안 slump
  mutating func fill(ratio: Float)                     // 시안 fill
  mutating func resize(width: Float, depth: Float, rng: inout SplitMix64) // h는 선형 보간
}
```

- [ ] **Step 1:** `git init`. `.gitignore`: `.build/`, `build/`, `.superpowers/`, `.DS_Store`. `Package.swift`에 `SnowCore` 라이브러리와 `SnowCoreTests`만 선언.
- [ ] **Step 2: 실패하는 점검 작성** (`PileTests`)
  - `depositStaysUnderCap`: 너비 200에 `deposit` 20000회 → 모든 `c`에서 `0 <= h[c] <= cap[c]`.
  - `slumpKeepsMassAndSoftensSteps`: 가운데 열만 100, `slump` 200회 → `mass` 오차 0.01 이하, 이웃 차이 최대 1.7 이하.
  - `narrowPilesDoNotCrash`: 너비 0, 1, 3, 5, 9에서 `deposit(column: 0)`, `slump`, `resize(width: 300, …)` 실행 가능.
- [ ] **Step 3:** `swift test --filter PileTests` → 컴파일 실패 확인.
- [ ] **Step 4:** 구현. 열이 0개인 더미는 모든 연산이 아무것도 하지 않는다.
- [ ] **Step 5:** `swift test --filter PileTests` → 통과.
- [ ] **Step 6:** `git add -A && git commit -m "feat: snow pile"` (`docs/` 포함).

### Task 2: 창 움직임에 따른 흘러내림

**Files:** Create `Sources/SnowCore/{World,WindowMotion}.swift`, `Tests/SnowCoreTests/MotionTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
```swift
public struct WindowSnapshot: Equatable, Sendable { public var id: UInt32; public var frame: Rect }
public struct SnowWindow: Sendable { public let id: UInt32; public internal(set) var frame: Rect; public internal(set) var pile: Pile
  var previous: SIMD2<Float>; var velocity: SIMD2<Float>; var slideSpeed: Float; var slideOffset: Float; var over: SIMD2<Float> }
public struct Lump: Sendable { public var position, velocity: SIMD2<Float>; public var mass, radius, wait, age: Float; public var bits: [SIMD3<Float>] }
public struct SnowWorld: Sendable {
  public init(width: Float, height: Float, topInset: Float, seed: UInt64)
  public internal(set) var windows: [SnowWindow]   // 뒤 → 앞
  public internal(set) var flakes: [Flake]         // 이동·착지는 Task 3
  public internal(set) var lumps: [Lump]
  public internal(set) var time: Float
  public var spawnsSnow: Bool                      // 기본 true
  public mutating func sync(_ snapshots: [WindowSnapshot], spaceChanged: Bool = false) // 이번엔 추가·이동만
  public mutating func step(dt: Float)
  mutating func crumble(window index: Int, velocity: SIMD2<Float>, spread: Float)
  func isCovered(_ point: SIMD2<Float>, above index: Int) -> Bool
}
public struct Flake: Sendable { public var position, velocity: SIMD2<Float>; public var z, fall, phase, frequency, spin: Float
  public var kind: Kind; public var isLoose: Bool; public var ghost: Float?; public var ride: Ride?
  public enum Kind: Int, Sendable { case dot, soft, star, crystal }
  public struct Ride: Sendable { public var window: UInt32; public var at, speed, direction, time: Float }
  static func grain(rng: inout SplitMix64) -> Flake }  // 시안 grain. shed·land가 쓰므로 여기서 만든다
```

- 옮길 시안 함수: `grain`, `step`의 창 반복부와 `lumps` 처리, `slide`, `creep`, `shed`(기준 `(7 + d*2.2) * DEPTH/38`), `crumble`, `lump`, `land`.
- `shed`가 만드는 알갱이는 `isLoose = true`, `kind = .dot`.

- [ ] **Step 1: 실패하는 점검 작성.** 공통 준비: 세계 1000×800, `topInset 0`, `spawnsSnow = false`, `flakes = []`, 창 하나(`x: 10, y: 400, w: 213, h: 200`), `fill(ratio: 1)`, 120 step 안정화 후 질량 측정, `dt = 1/60`로 `sync`+`step` 반복해 가로 이동, 이동 뒤 60 step. `lost = 1 - after/before`.
  - `stillWindowLosesNothing`: 이동 0 → `lost < 0.01`
  - `slowDragShedsALittle`: 60pt/s, 1.0s → `0.01...0.12`
  - `fastDragShedsMore`: 900pt/s, 0.35s → `0.25...0.50`
  - `flingDropsAlmostAll`: 2200pt/s, 0.15s → `>= 0.90`
  - `snowStaysFiniteAndNonNegative`: ±2000pt/s로 10회 왕복 → 모든 `h` 유한, `>= 0`
  - `crumbledSnowLandsBelow`: 위 창(너비 200, 가득)과 40pt 넓은 간격의 아래 창(`y: 600`, 너비 400, 빈 눈). `crumble(…, spread: 0.2)` 후 240 step → 아래 창 증가량 `>= 0.85 * 위 창 질량`
- [ ] **Step 2:** `swift test --filter MotionTests` → 실패 확인.
- [ ] **Step 3:** 구현. 낙설량이 범위를 벗어나면 점검 범위가 아니라 이식 오류부터 찾는다 (시안 실측: 5%, 37%, 96%).
- [ ] **Step 4:** `swift test --filter MotionTests` → 통과.
- [ ] **Step 5:** Commit `feat: window motion sheds snow`.

### Task 3: 내리는 눈

**Files:** Create `Sources/SnowCore/Flakes.swift`, `Tests/SnowCoreTests/FlakeTests.swift`; Modify `World.swift`

**Interfaces:**
- Consumes: `SnowWorld`, `Flake.grain`, `Pile.deposit`, `isCovered`.
- Produces: `Flake.isFront: Bool { !isLoose && z >= 0.815 }`, `static func SnowWorld.breeze(y: Float, time: Float) -> Float`.
- 옮길 시안 함수: `breeze`, `step`의 눈송이 생성·이동·착지부, `slopeAt`, `ride`.
- 시작 시 `width * 1.5`개를 화면 전체 높이에 뿌린다. 새로 내린 눈(`isLoose == false`)이 창에 닿으면 비탈 타기 판정 후, 남는 경우 확률 0.5로만 쌓는다. `isLoose`면 항상 쌓는다.
- **앞쪽 눈(`isFront`)은 착지·비탈 타기 없이 지나간다** (시안에 없는 규칙).

- [ ] **Step 1: 실패하는 점검 작성**
  - `twelvePercentAreFront`: `grain` 100_000회 → `z >= 0.815` 비율 `0.11...0.13`
  - `startsAlreadySnowing`: 새 세계(1000×800) → `flakes.count == 1500`, `y > 400`인 것이 500개 이상
  - `frontFlakesNeverPile`: 빈 창 위에 앞쪽 눈송이 200개만 떨어뜨림 → `mass == 0`
  - `hiddenTopCatchesNothing`: 뒤 창 윗면 전체를 앞 창이 덮음 → 60초 뒤 뒤 창 `mass == 0`
  - `piledSnowStaysThin`: 창 하나, 180초 → 모든 `h <= cap * 1.3 + 4`, 최대 `h <= 14`, `mass > 0`
  - `offscreenFlakesAreRemoved`: 60초 뒤 모든 눈송이가 `-80...width+80`, `y < height`, `flakes.count <= 7000`
- [ ] **Step 2:** `swift test --filter FlakeTests` → 실패 확인.
- [ ] **Step 3:** 구현.
- [ ] **Step 4:** `swift test` → 전부 통과 (Task 2 낙설량 포함).
- [ ] **Step 5:** Commit `feat: falling snow`.

### Task 4: 실제 창 목록과 맞추기

**Files:** Create `Sources/SnowCore/WindowSync.swift`, `Tests/SnowCoreTests/SyncTests.swift`

**Interfaces:**
- Produces:
```swift
public enum WindowList {
  public static func parse(_ raw: [[String: Any]], excludingPID: Int32) -> [WindowSnapshot]  // 뒤 → 앞
  public static func current(excludingPID: Int32) -> [WindowSnapshot]   // CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements])
  public static func hasFullScreen(_ windows: [WindowSnapshot], screen: Rect) -> Bool
}
extension SnowWorld { public mutating func settle() }  // 다음 sync를 흔들림 없이 받는다
```
- `parse`: layer 0, alpha > 0.05, 너비 ≥ 80, 높이 ≥ 40만. 입력은 앞 → 뒤이므로 뒤집는다. 이름 키는 읽지 않는다.
- `sync` 규칙: 새 창은 빈 눈으로 추가. 순서는 스냅샷을 따른다. 크기가 바뀌면 `pile.resize` 후 `previous`를 새 위치로(흔들림 아님). 한 번에 1개 사라지면 `crumble(velocity: .zero, spread: 0.35)`. 2개 이상 동시에, 또는 `spaceChanged`면 ID별로 보관하고 돌아오면 복원(보관은 최대 100개, 오래된 것부터 버림). `frame.y <= topInset + 1`인 창은 눈을 받지 않고, 처음 그렇게 될 때 한 번 `crumble`한다.

- [ ] **Step 1: 실패하는 점검 작성**
  - `parseKeepsOnlyNormalWindows`: layer 25, alpha 0, 너비 20, 내 PID 항목은 제외, 남은 2개는 순서 반전
  - `oneClosedWindowDropsItsSnow`: 2개 중 1개 제거 → `lumps.count > 0`
  - `manyVanishingWindowsAreRestored`: 눈 있는 창 3개 모두 제거 → `lumps.isEmpty`; 다시 넣으면 `mass` 동일
  - `spaceChangeKeepsSnow`: 창 1개, `spaceChanged: true`로 제거 → `lumps.isEmpty`, 복원 시 `mass` 동일
  - `resizeIsNotAJolt`: 너비 300→150, x도 함께 이동 → 다음 step 뒤 `lumps.isEmpty`, 열 수 75
  - `teleportDropsTheCap`: 한 번에 800pt 이동 → `mass < 10%`
  - `settleAbsorbsAJumpAfterPause`: `settle()` 후 800pt 이동 sync → `lumps.isEmpty`, `mass` 변화 1% 미만
  - `windowUnderMenuBarGetsNoSnow`: `topInset 25`, `y 25` → 60초 뒤 `mass == 0`
  - `oddFramesDoNotCrash`: `x: -500`, `x: width-10`, `y: height+100`, 너비 80↔2000 번갈아 → 600 step 실행 가능
  - `fullScreenIsDetected`: 화면 전체 프레임 → `true`, 메뉴 막대 아래에서 시작하는 큰 창 → `false`
- [ ] **Step 2:** `swift test --filter SyncTests` → 실패 확인.
- [ ] **Step 3:** 구현.
- [ ] **Step 4:** `swift test` → 전부 통과.
- [ ] **Step 5:** Commit `feat: sync with real windows`.

### Task 5: 치우기와 그리기

**Files:** Create `Sources/SnowCore/Clearing.swift`, `Sources/SnowRender/{Renderer,Shaders,SpriteAtlas}.swift`, `Tests/SnowCoreTests/ClearingTests.swift`, `Tests/SnowRenderTests/MaskTests.swift`; Modify `Package.swift`, `World.swift`, `Flakes.swift`, `WindowMotion.swift`(바람 중에는 착지·비탈 타기 없음, 덩어리에도 바람)

**Interfaces:**
- Produces:
```swift
extension SnowWorld { public mutating func sweep(at: SIMD2<Float>, dx: Float)   // 시안 sweep, R = 26
                      public mutating func blow() }                              // 시안 gust 2.5초
public final class Renderer {
  public init(device: MTLDevice, pixelFormat: MTLPixelFormat) throws
  public func draw(_ world: SnowWorld, pass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer, viewSize: SIMD2<Float>) // viewSize는 pt
}
```
- 옮길 시안 함수: `sweep`, `scrape`, `puff`, `step`의 gust 부분 / `sprite`, `glow`, `arms`, `SIZE`, `stamp`, `pile`, `draw`.
- 눈송이 4종은 시작할 때 CoreGraphics로 한 장의 텍스처에 그리고, 인스턴스 사각형으로 한 번에 그린다. 배경은 완전 투명, 알파는 premultiplied.
- 그리는 순서: ① 덩어리와 `!isFront && ride == nil` 눈송이 ② 창마다 뒤→앞: 창 영역(모서리 반경 10)을 투명하게 지움 → 그 창의 눈 더미 → 그 창을 타는 알갱이 ③ `isFront` 눈송이.

- [ ] **Step 1: 실패하는 점검 작성**
  - `sweepRemovesOnlyUnderCursor`: 가득 찬 너비 300 창, 가운데 윗면에 `sweep` → 가운데 열 감소, 양 끝 30열 변화 없음
  - `sweepIgnoresHiddenSnow`: 앞 창에 가려진 뒤 창 더미 → 변화 없음
  - `blowClearsWindows`: `blow()` 후 3초(`spawnsSnow=false`) → `mass < 10%`
  - `MaskTests` (400×400 오프스크린 텍스처에 그리고 알파를 읽음): `rearFlakeIsHiddenByWindow`(알파 0), `frontFlakeShowsOverWindow`(> 0), `pileShowsAboveItsWindow`(> 0), `frontWindowHidesBackPile`(0)
- [ ] **Step 2:** `swift test --filter "ClearingTests|MaskTests"` → 실패 확인.
- [ ] **Step 3:** 구현.
- [ ] **Step 4:** `swift test` → 전부 통과.
- [ ] **Step 5:** Commit `feat: clearing and rendering`.

### Task 6: 앱

**Files:** Create `Sources/SnowScreen/{main,AppController,OverlayView}.swift`, `scripts/make-app.sh`; Modify `Package.swift`

**Interfaces:** Consumes `SnowWorld`, `WindowList`, `Renderer`. Produces `build/SnowScreen.app`.

- 투명 창: 테두리 없음, `ignoresMouseEvents`, 배경 투명, 레벨 `.statusBar`보다 1 위, `collectionBehavior [.canJoinAllSpaces, .stationary, .ignoresCycle]`, 크기는 주 화면 전체.
- 매 프레임(`NSView.displayLink`): 창 목록 읽기 → `sync` → ⌥가 눌려 있고 커서가 움직였으면 `sweep`(`NSEvent.modifierFlags`, `NSEvent.mouseLocation`의 y 뒤집기) → `step` → 그리기.
- `topInset`은 `screen.frame.maxY - screen.visibleFrame.maxY`.
- 멈춤: 잠자기·화면 꺼짐(`NSWorkspace` 알림), 잠금(`com.apple.screenIsLocked` / `…Unlocked` 분산 알림), `hasFullScreen`. 멈추면 아무것도 그리지 않고, 재개할 때 `settle()`.
- `activeSpaceDidChangeNotification` → 다음 `sync`에 `spaceChanged: true`.
- `didChangeScreenParametersNotification` → 창 크기를 맞추고 `SnowWorld` 새로 만듦.
- 메뉴 막대 아이콘(SF Symbol `snowflake`, 접근성 설명 "눈 오는 화면"). 항목: `눈 끄기`/`눈 켜기`, `눈 날리기`, `종료`. 끄면 투명 창을 숨기고 display link를 멈추고 세계를 버린다.
- `make-app.sh`: `swift build -c release`, `build/SnowScreen.app` 구성(`CFBundleIdentifier local.snowscreen`, `LSUIElement true`), `codesign -s - --force`.

- [ ] **Step 1:** 위대로 구현.
- [ ] **Step 2:** `swift test` → 통과. `./scripts/make-app.sh` → 종료 코드 0.
- [ ] **Step 3:** `open build/SnowScreen.app` 후 확인하고 결과를 항목별로 기록: 권한 창이 안 뜸 / 클릭·타이핑 통과 / Dock 아이콘 없음 / 창 위에 쌓임 / 끌기·닫기·최소화·데스크톱 전환 / 전체 화면에서 멈춤 / 메뉴 세 항목 / ⌥ 문지르기 / 해상도 변경 후 정상.
- [ ] **Step 4:** Commit `feat: menu bar snow app`.

### Task 7: 실제 맥에서 가벼움과 느낌 맞추기

**Files:** Modify 필요한 상수만 (`WindowMotion.swift`, `Flakes.swift`)

- [ ] **Step 1:** 창을 빠르게 끌어 가리는 영역과 눈 더미의 지연을 확인한다(설계의 첫 위험). 눈에 띄게 어긋나면 사용자에게 알린다.
- [ ] **Step 2:** 창 2개와 30개 이상에서 각각 60초 측정: `top -l 30 -s 2 -stats pid,command,cpu,mem -pid $(pgrep -x SnowScreen)` → 평균 CPU ≤ 10, 메모리 ≤ 100M. 못 미치면 눈송이 수(`width * 1.5`)와 프레임 수(30fps)를 순서대로 줄인다.
- [ ] **Step 3:** 낙설량이 실제 창에서 설계의 표와 다르게 느껴지면 `SLIP`, `FLING`, `LIFT`만 조정하고 `swift test`로 확인.
- [ ] **Step 4:** 사용자에게 눈송이 밀도, 흘러내림, ⌥ 문지르기, 눈 날리기를 확인받는다.
- [ ] **Step 5:** Commit `tune: calibrate on real windows`.
