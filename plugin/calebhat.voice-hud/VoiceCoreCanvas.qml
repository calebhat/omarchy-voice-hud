import QtQuick

Item {
  id: core

  property string visualStatus: "idle"      // idle | listening | transcribing | thinking | speaking | error
  property string visualMode: "assistant"   // assistant | code | custom
  property real micLevel: 0.0
  property bool handsFree: false
  property bool compact: false
  property bool active: true
  property color accentColor: "#529eea"
  property color fgColor: "#e6edf3"
  property color bgColor: "#0b1018"

  property real animTime: 0.0
  property real smoothLevel: 0.0

  // Coupled kinematic coordinates
  property real driverAngle: 0.25       // 12T involute motor pinion
  property real camAngle: 0.65          // Upper-left 3-notch scalloped cam
  property real collarAngle: 0.20       // Central iris collar (rotates when unclamped)
  property real irisOpen: 0.36
  property real shimmerPhase: 0.0

  // Stochastic autonomous regimes
  property real motorTargetVel: 0.85
  property real motorVel: 0.85
  property real motorTimer: 1.4

  property real camTargetVel: 0.48
  property real camVel: 0.48
  property real camTimer: 2.0

  property real irisJitterTarget: 0.0
  property real irisJitter: 0.0
  property real irisTimer: 0.8

  // 2 dedicated corridor caliper clamps (upper-right & left)
  property var clawTarget: [0.95, 0.22]
  property var clawVal: [0.95, 0.22]
  property var clawTimer: [1.5, 2.7]
  property var clawSpark: [0.0, 0.0]

  // 3 flush perimeter servo-bolt + sliding shutter doors
  property var gateTarget: [0.04, 0.88, 0.38]
  property var gateVal: [0.04, 0.88, 0.38]
  property var gateTimer: [2.1, 1.3, 3.3]

  readonly property bool isFast: visualStatus === "listening" || visualStatus === "transcribing" || visualStatus === "thinking" || visualStatus === "speaking"

  function randRange(a, b) {
    return a + Math.random() * (b - a)
  }

  function approach(cur, target, rate) {
    return cur + (target - cur) * rate
  }

  Timer {
    id: frameTimer
    // 60fps (16ms) during active listening/speaking/thinking; low-power 15fps (66ms) when idle; 0Hz when hidden/inactive.
    interval: core.isFast ? 16 : 66
    running: core.visible && core.active && core.opacity > 0.01
    repeat: true
    onTriggered: {
      var dt = interval / 1000.0
      core.animTime += dt
      var t = core.animTime
      var st = core.visualStatus

      // 1. Organic energy envelope
      var targetLvl = 0.0
      if (st === "listening") {
        targetLvl = Math.max(0.28, Math.min(1.0, core.micLevel * 1.15 + 0.18 * Math.random()))
      } else if (st === "speaking") {
        var phrase = Math.max(0, Math.sin(t * 3.1 + Math.sin(t * 0.9) * 2.0))
        targetLvl = 0.25 + phrase * (0.45 + 0.30 * Math.random())
      } else if (st === "thinking" || st === "transcribing") {
        targetLvl = 0.45 + 0.42 * Math.random()
      } else {
        targetLvl = 0.12 + 0.08 * Math.sin(t * 1.45) + 0.03 * Math.cos(t * 3.3)
      }
      core.smoothLevel += (targetLvl - core.smoothLevel) * 0.24
      var lvl = core.smoothLevel

      // 2. Stochastic Gear-Train Motor Regime
      core.motorTimer -= dt
      if (core.motorTimer <= 0) {
        var r = Math.random()
        if (st === "thinking" || st === "transcribing") {
          core.motorTimer = core.randRange(0.20, 0.80)
          if (r < 0.20) core.motorTargetVel = 0.0
          else if (r < 0.42) core.motorTargetVel = -core.randRange(1.6, 3.2)
          else core.motorTargetVel = core.randRange(2.2, 4.4)
        } else if (st === "listening") {
          core.motorTimer = core.randRange(0.45, 1.35)
          core.motorTargetVel = -core.randRange(0.6, 2.0) * (0.6 + lvl)
        } else if (st === "speaking") {
          core.motorTimer = core.randRange(0.32, 1.05)
          core.motorTargetVel = (r < 0.18 ? 0.15 : 1.0) * core.randRange(0.9, 2.6)
        } else {
          core.motorTimer = core.randRange(0.85, 3.6)
          if (r < 0.24) core.motorTargetVel = 0.0
          else if (r < 0.40) core.motorTargetVel = -core.randRange(0.35, 0.95)
          else if (r < 0.78) core.motorTargetVel = core.randRange(0.40, 1.10)
          else core.motorTargetVel = core.randRange(1.6, 2.8)
        }
      }
      core.motorVel += (core.motorTargetVel - core.motorVel) * (st === "thinking" ? 0.25 : 0.11)
      core.driverAngle = (core.driverAngle + dt * core.motorVel) % (Math.PI * 2)

      // 3. Stochastic Cam Disk Regime
      core.camTimer -= dt
      if (core.camTimer <= 0) {
        core.camTimer = (st === "thinking") ? core.randRange(0.30, 1.0) : core.randRange(1.1, 4.0)
        var cr = Math.random()
        if (st === "thinking") core.camTargetVel = (cr < 0.32 ? -1 : 1) * core.randRange(0.9, 2.4)
        else if (cr < 0.26) core.camTargetVel = 0.0
        else core.camTargetVel = (cr < 0.44 ? -0.45 : 1.0) * core.randRange(0.30, 0.95)
      }
      core.camVel += (core.camTargetVel - core.camVel) * 0.10
      core.camAngle = (core.camAngle + dt * core.camVel) % (Math.PI * 2)
      core.shimmerPhase += dt * (st === "speaking" ? 5.6 : (st === "thinking" ? 7.4 : 1.9))

      // 4. 2 Autonomous Corridor Caliper Claws
      var cTargets = core.clawTarget.slice()
      var cVals = core.clawVal.slice()
      var cTimers = core.clawTimer.slice()
      var cSparks = core.clawSpark.slice()
      var snapRate = (st === "thinking") ? 0.34 : 0.20

      for (var ci = 0; ci < 2; ci++) {
        cTimers[ci] -= dt
        if (cTimers[ci] <= 0) {
          var roll = Math.random()
          if (st === "listening") {
            cTimers[ci] = core.randRange(0.28, 0.95)
            cTargets[ci] = core.randRange(0.02, 0.24)
          } else if (st === "thinking" || st === "transcribing") {
            cTimers[ci] = core.randRange(0.18, 0.65)
            cTargets[ci] = (roll < 0.50) ? 1.0 : (roll < 0.80 ? core.randRange(0.04, 0.20) : core.randRange(0.45, 0.70))
          } else if (st === "speaking") {
            cTimers[ci] = core.randRange(0.22, 0.78)
            cTargets[ci] = core.randRange(0.15, 0.88)
          } else {
            cTimers[ci] = core.randRange(0.9, 4.2)
            if (roll < 0.50) cTargets[ci] = 0.98
            else if (roll < 0.82) cTargets[ci] = core.randRange(0.04, 0.20)
            else cTargets[ci] = core.randRange(0.48, 0.66)
          }
        }
        var prevC = cVals[ci]
        cVals[ci] = Math.max(0.0, Math.min(1.0, core.approach(prevC, cTargets[ci], snapRate)))
        if (prevC < 0.86 && cVals[ci] >= 0.86) cSparks[ci] = 1.0
        cSparks[ci] = Math.max(0.0, cSparks[ci] - dt * 2.8)
      }
      core.clawTarget = cTargets
      core.clawVal = cVals
      core.clawTimer = cTimers
      core.clawSpark = cSparks

      // Iris collar rotation physically braked by the 2 clamping calipers
      var brake = Math.max(0.05, 1.0 - (cVals[0] + cVals[1]) * 0.46)
      core.collarAngle = (core.collarAngle + dt * core.motorVel * 0.22 * brake) % (Math.PI * 2)

      // 5. 3 Autonomous Perimeter Servo-Bolt Shutter Doors
      var gTargets = core.gateTarget.slice()
      var gVals = core.gateVal.slice()
      var gTimers = core.gateTimer.slice()
      var gRate = (st === "thinking") ? 0.24 : 0.14
      for (var gi = 0; gi < 3; gi++) {
        gTimers[gi] -= dt
        if (gTimers[gi] <= 0) {
          var gr = Math.random()
          if (st === "listening") {
            gTimers[gi] = core.randRange(0.4, 1.4)
            gTargets[gi] = core.randRange(0.78, 1.0)
          } else if (st === "thinking" || st === "transcribing") {
            gTimers[gi] = core.randRange(0.25, 0.95)
            gTargets[gi] = (gr < 0.45) ? 0.0 : (gr < 0.82 ? 0.96 : 0.45)
          } else if (st === "speaking") {
            gTimers[gi] = core.randRange(0.35, 1.2)
            gTargets[gi] = core.randRange(0.25, 0.95)
          } else {
            gTimers[gi] = core.randRange(1.2, 5.4)
            if (gr < 0.42) gTargets[gi] = 0.0
            else if (gr < 0.72) gTargets[gi] = core.randRange(0.34, 0.54)
            else gTargets[gi] = core.randRange(0.84, 1.0)
          }
        }
        gVals[gi] = Math.max(0.0, Math.min(1.0, core.approach(gVals[gi], gTargets[gi], gRate)))
      }
      core.gateTarget = gTargets
      core.gateVal = gVals
      core.gateTimer = gTimers

      // 6. Stochastic Iris Aperture
      core.irisTimer -= dt
      if (core.irisTimer <= 0) {
        core.irisTimer = (st === "thinking") ? core.randRange(0.15, 0.50) : core.randRange(0.5, 2.2)
        core.irisJitterTarget = core.randRange(-0.10, 0.14)
      }
      core.irisJitter += (core.irisJitterTarget - core.irisJitter) * 0.18
      var baseIris = 0.34 + 0.08 * Math.sin(t * 1.7) + core.irisJitter
      if (st === "listening") baseIris = 0.66 + lvl * 0.28
      else if (st === "speaking") baseIris = 0.38 + lvl * 0.48
      else if (st === "thinking" || st === "transcribing") baseIris = 0.24 + lvl * 0.34 + core.irisJitter
      core.irisOpen += (Math.max(0.12, Math.min(0.95, baseIris)) - core.irisOpen) * 0.22

      canvas.requestPaint()
    }
  }

  onVisualStatusChanged: {
    core.motorTimer = 0.02
    core.clawTimer = [0.02, 0.05]
    core.gateTimer = [0.02, 0.06, 0.10]
    canvas.requestPaint()
  }
  onVisualModeChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Threaded

    function hexRgba(hex, a) {
      var h = hex.charAt(0) === "#" ? hex.slice(1) : hex
      var r = parseInt(h.slice(0, 2), 16)
      var g = parseInt(h.slice(2, 4), 16)
      var b = parseInt(h.slice(4, 6), 16)
      return "rgba(" + r + "," + g + "," + b + "," + Math.max(0, Math.min(1, a)).toFixed(3) + ")"
    }

    function palette() {
      if (core.visualStatus === "listening") {
        return { primary: "#1ef2a6", secondary: "#38e8ff", tertiary: "#a3ff57", bodyDark: "#0b1a20", bodyMid: "#14353f", metal: "#7ae2d0", coreHot: "#ebfff8" }
      }
      if (core.visualStatus === "thinking" || core.visualStatus === "transcribing") {
        return { primary: "#ffb422", secondary: "#ff5c39", tertiary: "#ffe066", bodyDark: "#1d140a", bodyMid: "#382411", metal: "#f5b041", coreHot: "#fff8dc" }
      }
      if (core.visualStatus === "speaking") {
        return { primary: "#48e2ff", secondary: "#b266ff", tertiary: "#ff54c8", bodyDark: "#111226", bodyMid: "#231f44", metal: "#93c5fd", coreHot: "#effbff" }
      }
      if (core.visualStatus === "error") {
        return { primary: "#ff476f", secondary: "#fb923c", tertiary: "#fda4af", bodyDark: "#200c12", bodyMid: "#3a1520", metal: "#fda4af", coreHot: "#ffe4e6" }
      }
      if (core.visualMode !== "assistant") {
        return { primary: "#3ce9ff", secondary: "#6366f1", tertiary: "#2dd4bf", bodyDark: "#0c1424", bodyMid: "#172945", metal: "#7dd3fc", coreHot: "#e6faff" }
      }
      return { primary: "#46d8ff", secondary: "#9461ff", tertiary: "#22d3ee", bodyDark: "#0c1422", bodyMid: "#192a44", metal: "#7fb4e8", coreHot: "#e8fbff" }
    }

    // Mathematically exact 20-degree involute spur gear
    function drawInvoluteSpurGear(ctx, cx, cy, m, z, angle, strokeCol, fillDark, fillLight, hubCol, lw, spokes) {
      var alpha = 20.0 * Math.PI / 180.0
      var rp = 0.5 * m * z
      var rb = rp * Math.cos(alpha)
      var ra = rp + 0.95 * m
      var rf = Math.max(3.0, rp - 1.20 * m)
      var invAlpha = Math.tan(alpha) - alpha
      var halfPitchTooth = (Math.PI / (2.0 * z)) * 0.95
      var halfBaseTooth = halfPitchTooth + invAlpha
      var uMax = Math.sqrt(Math.max(0.0, (ra * ra) / (rb * rb) - 1.0))
      var uMin = (rf > rb) ? Math.sqrt((rf * rf) / (rb * rb) - 1.0) : 0.0
      var phiTip = uMax - Math.atan(uMax)
      var step = (Math.PI * 2.0) / z
      var samples = 6

      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(angle)

      ctx.beginPath()
      for (var i = 0; i < z; i++) {
        var tc = i * step
        var leftBaseA = tc - halfBaseTooth
        var rightBaseA = tc + halfBaseTooth
        var nextLeftBaseA = (i + 1) * step - halfBaseTooth

        var leftRootA = leftBaseA - (rf < rb ? 0.015 : 0.0)
        var rightRootA = rightBaseA + (rf < rb ? 0.015 : 0.0)
        var nextLeftRootA = nextLeftBaseA - (rf < rb ? 0.015 : 0.0)

        if (i === 0) ctx.moveTo(Math.cos(leftRootA) * rf, Math.sin(leftRootA) * rf)
        else ctx.lineTo(Math.cos(leftRootA) * rf, Math.sin(leftRootA) * rf)

        if (rf < rb) ctx.lineTo(Math.cos(leftBaseA) * rb, Math.sin(leftBaseA) * rb)

        for (var s = 0; s <= samples; s++) {
          var u = uMin + (uMax - uMin) * (s / samples)
          var r = rb * Math.sqrt(1.0 + u * u)
          var a = leftBaseA + (u - Math.atan(u))
          ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r)
        }

        ctx.arc(0, 0, ra, leftBaseA + phiTip, rightBaseA - phiTip, false)

        for (var s2 = samples; s2 >= 0; s2--) {
          var u2 = uMin + (uMax - uMin) * (s2 / samples)
          var r2 = rb * Math.sqrt(1.0 + u2 * u2)
          var a2 = rightBaseA - (u2 - Math.atan(u2))
          ctx.lineTo(Math.cos(a2) * r2, Math.sin(a2) * r2)
        }

        if (rf < rb) ctx.lineTo(Math.cos(rightBaseA) * rb, Math.sin(rightBaseA) * rb)
        ctx.lineTo(Math.cos(rightRootA) * rf, Math.sin(rightRootA) * rf)
        ctx.arc(0, 0, rf, rightRootA, nextLeftRootA, false)
      }
      ctx.closePath()

      var gGrad = ctx.createRadialGradient(-rp * 0.25, -rp * 0.25, rf * 0.1, 0, 0, ra)
      gGrad.addColorStop(0.0, fillLight)
      gGrad.addColorStop(0.72, fillDark)
      gGrad.addColorStop(1.0, fillLight)
      ctx.fillStyle = gGrad
      ctx.fill()
      ctx.strokeStyle = strokeCol
      ctx.lineWidth = lw
      ctx.lineJoin = "round"
      ctx.stroke()

      if (spokes > 0 && rf > 11) {
        var innerRim = rf * 0.80
        var hubOuter = rf * 0.36
        var gapA = 0.24
        var sectorSpan = (Math.PI * 2.0) / spokes
        for (var k = 0; k < spokes; k++) {
          var ka0 = k * sectorSpan + gapA
          var ka1 = (k + 1) * sectorSpan - gapA
          if (ka1 <= ka0) continue
          ctx.beginPath()
          ctx.arc(0, 0, innerRim, ka0, ka1, false)
          ctx.arc(0, 0, hubOuter, ka1, ka0, true)
          ctx.closePath()
          ctx.fillStyle = "rgba(5, 9, 16, 0.88)"
          ctx.fill()
          ctx.strokeStyle = strokeCol
          ctx.lineWidth = lw * 0.75
          ctx.stroke()
        }
      }

      var hubR = Math.max(3.2, rf * 0.24)
      ctx.beginPath()
      ctx.arc(0, 0, hubR, 0, Math.PI * 2)
      ctx.fillStyle = fillDark
      ctx.fill()
      ctx.strokeStyle = strokeCol
      ctx.lineWidth = lw
      ctx.stroke()

      ctx.beginPath()
      ctx.arc(0, 0, Math.max(1.8, hubR * 0.44), 0, Math.PI * 2)
      ctx.fillStyle = hubCol
      ctx.fill()
      ctx.restore()
    }

    function drawMachinedLink(ctx, x1, y1, x2, y2, w1, w2, bodyFill, borderCol, slotCol, boltCol) {
      var dx = x2 - x1, dy = y2 - y1
      var len = Math.sqrt(dx * dx + dy * dy)
      if (len < 2) return
      var ang = Math.atan2(dy, dx)

      ctx.save()
      ctx.translate(x1, y1)
      ctx.rotate(ang)

      ctx.beginPath()
      ctx.arc(1.5, 2.0, w1, Math.PI * 0.5, Math.PI * 1.5, false)
      ctx.lineTo(len + 1.5, -w2 + 2.0)
      ctx.arc(len + 1.5, 2.0, w2, -Math.PI * 0.5, Math.PI * 0.5, false)
      ctx.closePath()
      ctx.fillStyle = "rgba(0,0,0,0.45)"
      ctx.fill()

      ctx.beginPath()
      ctx.arc(0, 0, w1, Math.PI * 0.5, Math.PI * 1.5, false)
      ctx.lineTo(len, -w2)
      ctx.arc(len, 0, w2, -Math.PI * 0.5, Math.PI * 0.5, false)
      ctx.closePath()
      ctx.fillStyle = bodyFill
      ctx.fill()
      ctx.strokeStyle = borderCol
      ctx.lineWidth = 1.25
      ctx.stroke()

      if (len > (w1 + w2 + 8) && Math.min(w1, w2) >= 2.5) {
        var sw = Math.max(1.0, Math.min(w1, w2) * 0.34)
        ctx.beginPath()
        ctx.moveTo(w1 + 3, 0)
        ctx.lineTo(len - w2 - 3, 0)
        ctx.strokeStyle = slotCol
        ctx.lineWidth = sw * 2
        ctx.lineCap = "round"
        ctx.stroke()
      }

      var ends = [{ x: 0, r: w1 * 0.50 }, { x: len, r: w2 * 0.50 }]
      for (var ei = 0; ei < ends.length; ei++) {
        ctx.beginPath()
        ctx.arc(ends[ei].x, 0, Math.max(1.6, ends[ei].r), 0, Math.PI * 2)
        ctx.fillStyle = boltCol
        ctx.fill()
      }
      ctx.restore()
    }

    function drawCorridorCaliper(ctx, cx, cy, R, mountAngle, engage, spark, pal, isCompact) {
      var pivotR = R * 0.84
      var px = cx + Math.cos(mountAngle) * pivotR
      var py = cy + Math.sin(mountAngle) * pivotR

      var inward = mountAngle + Math.PI
      var swing = (1.0 - engage) * 0.56 - 0.06
      var armLen = R * (isCompact ? 0.36 : 0.45)
      var elbowA = inward + swing + 0.34
      var ex = px + Math.cos(elbowA) * (armLen * 0.54)
      var ey = py + Math.sin(elbowA) * (armLen * 0.54)

      var tipA = inward + swing * 0.46 - 0.24
      var tx = ex + Math.cos(tipA) * (armLen * 0.56)
      var ty = ey + Math.sin(tipA) * (armLen * 0.56)

      if (!isCompact) {
        ctx.save()
        ctx.translate(px, py)
        ctx.rotate(mountAngle)
        ctx.fillStyle = hexRgba(pal.bodyDark, 0.97)
        ctx.strokeStyle = hexRgba(pal.metal, 0.80)
        ctx.lineWidth = 1.2
        ctx.fillRect(-5, -7, 11, 14)
        ctx.strokeRect(-5, -7, 11, 14)
        ctx.restore()

        var anchorA = mountAngle + 0.24
        var ax = cx + Math.cos(anchorA) * (R * 0.86)
        var ay = cy + Math.sin(anchorA) * (R * 0.86)
        var midX = ax + (ex - ax) * 0.54
        var midY = ay + (ey - ay) * 0.54
        drawMachinedLink(ctx, ax, ay, midX, midY, 3.0, 2.7, hexRgba(pal.bodyMid, 0.96), hexRgba(pal.secondary, 0.88), "rgba(5,9,16,0.75)", pal.metal)
        ctx.beginPath()
        ctx.moveTo(midX, midY)
        ctx.lineTo(ex, ey)
        ctx.strokeStyle = hexRgba(pal.coreHot, 0.90)
        ctx.lineWidth = 2.0
        ctx.lineCap = "round"
        ctx.stroke()
      }

      drawMachinedLink(
        ctx, px, py, ex, ey,
        isCompact ? 3.0 : 5.0,
        isCompact ? 2.4 : 4.1,
        hexRgba(pal.bodyMid, 0.97),
        hexRgba(engage > 0.75 ? pal.coreHot : pal.primary, 0.94),
        hexRgba(pal.secondary, 0.65),
        pal.coreHot
      )

      var jdx = tx - ex, jdy = ty - ey
      var jlen = Math.sqrt(jdx * jdx + jdy * jdy)
      var jang = Math.atan2(jdy, jdx)
      ctx.save()
      ctx.translate(ex, ey)
      ctx.rotate(jang)
      var jw0 = isCompact ? 2.5 : 4.2
      var jw1 = isCompact ? 1.4 : 2.4
      ctx.beginPath()
      ctx.arc(0, 0, jw0, Math.PI * 0.5, Math.PI * 1.5, false)
      ctx.lineTo(jlen * 0.72, -jw0 * 0.95)
      ctx.lineTo(jlen + jw1, -jw1 * 0.30)
      ctx.lineTo(jlen + jw1 * 0.3, jw1 * 1.25)
      ctx.lineTo(jlen * 0.60, jw0 * 0.55)
      ctx.closePath()
      ctx.fillStyle = hexRgba(pal.bodyDark, 0.97)
      ctx.fill()
      ctx.strokeStyle = hexRgba(engage > 0.75 ? pal.coreHot : pal.primary, 0.95)
      ctx.lineWidth = isCompact ? 1.1 : 1.4
      ctx.stroke()

      ctx.beginPath()
      ctx.moveTo(jw0 + 2, -0.5)
      ctx.lineTo(jlen * 0.76, -0.5)
      ctx.strokeStyle = engage > 0.75 ? pal.coreHot : hexRgba(pal.primary, 0.78)
      ctx.lineWidth = isCompact ? 1.0 : 1.6
      ctx.lineCap = "round"
      ctx.stroke()
      ctx.restore()

      ctx.beginPath()
      ctx.arc(ex, ey, isCompact ? 1.7 : 2.5, 0, Math.PI * 2)
      ctx.fillStyle = pal.coreHot
      ctx.fill()

      if (spark > 0.04) {
        var spR = R * (0.04 + (1.0 - spark) * 0.12)
        var sGrad = ctx.createRadialGradient(tx, ty, 0.5, tx, ty, spR)
        sGrad.addColorStop(0.0, hexRgba(pal.coreHot, spark))
        sGrad.addColorStop(0.45, hexRgba(pal.primary, spark * 0.78))
        sGrad.addColorStop(1.0, "rgba(0,0,0,0)")
        ctx.fillStyle = sGrad
        ctx.beginPath()
        ctx.arc(tx, ty, spR, 0, Math.PI * 2)
        ctx.fill()
      }
    }

    function drawShutterGate(ctx, cx, cy, R, startA, spanA, openAmount, pal, isCompact) {
      var railR = R * 0.905

      ctx.beginPath()
      ctx.arc(cx, cy, railR, startA, startA + spanA)
      ctx.strokeStyle = hexRgba(pal.metal, 0.22)
      ctx.lineWidth = 1.4
      ctx.stroke()

      if (!isCompact && openAmount > 0.08) {
        var expEnd = startA + spanA * Math.min(0.95, openAmount * 0.88)
        ctx.beginPath()
        ctx.arc(cx, cy, railR - 3.5, startA + 0.05, expEnd)
        ctx.strokeStyle = hexRgba(pal.tertiary, openAmount * 0.90)
        ctx.lineWidth = 2.0
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(cx, cy, railR - 7.0, startA + 0.08, expEnd - 0.05)
        ctx.strokeStyle = hexRgba(pal.primary, openAmount * 0.45)
        ctx.lineWidth = 1.1
        ctx.stroke()
      }

      var slideOffset = openAmount * spanA * 0.36
      var radLift = openAmount * R * (isCompact ? 0.045 : 0.068)
      var rIn = railR + radLift - (isCompact ? 1.8 : 3.2)
      var rOut = railR + radLift + (isCompact ? 2.4 : 4.8)
      var shStart = startA + 0.06 + slideOffset
      var shEnd = startA + spanA * 0.78 + slideOffset * 0.55

      ctx.beginPath()
      ctx.arc(cx, cy, rOut, shStart, shEnd, false)
      ctx.arc(cx, cy, rIn, shEnd, shStart, true)
      ctx.closePath()
      ctx.fillStyle = hexRgba(pal.bodyMid, 0.95)
      ctx.fill()
      ctx.strokeStyle = hexRgba(openAmount > 0.5 ? pal.primary : pal.secondary, 0.88)
      ctx.lineWidth = isCompact ? 1.0 : 1.35
      ctx.stroke()

      if (!isCompact) {
        ctx.beginPath()
        ctx.arc(cx, cy, (rIn + rOut) * 0.5, shStart + 0.08, shEnd - 0.08)
        ctx.strokeStyle = hexRgba(openAmount > 0.5 ? pal.coreHot : pal.primary, 0.65)
        ctx.lineWidth = 1.3
        ctx.stroke()
        var rvR = (rIn + rOut) * 0.5
        for (var rv = 0; rv < 2; rv++) {
          var rva = rv === 0 ? (shStart + 0.035) : (shEnd - 0.035)
          ctx.beginPath()
          ctx.arc(cx + Math.cos(rva) * rvR, cy + Math.sin(rva) * rvR, 1.7, 0, Math.PI * 2)
          ctx.fillStyle = pal.coreHot
          ctx.fill()
        }

        var lockDepth = Math.max(0.0, 1.0 - openAmount * 1.45)
        ctx.save()
        ctx.translate(cx, cy)
        ctx.rotate(startA)

        ctx.fillStyle = hexRgba(pal.bodyDark, 0.98)
        ctx.strokeStyle = hexRgba(pal.metal, 0.82)
        ctx.lineWidth = 1.25
        ctx.fillRect(R * 0.87, -5.2, R * 0.11, 10.4)
        ctx.strokeRect(R * 0.87, -5.2, R * 0.11, 10.4)

        if (lockDepth > 0.06) {
          var tongueLen = lockDepth * 10.5
          ctx.fillStyle = lockDepth > 0.65 ? pal.coreHot : hexRgba(pal.primary, 0.92)
          ctx.fillRect(R * 0.895, 5.2, 4.2, tongueLen)
        }

        ctx.beginPath()
        ctx.arc(R * 0.925, 0, 2.0, 0, Math.PI * 2)
        ctx.fillStyle = lockDepth > 0.65 ? pal.coreHot : pal.tertiary
        ctx.fill()
        ctx.restore()
      }
    }

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      if (w <= 2 || h <= 2) return
      ctx.clearRect(0, 0, w, h)

      var cx = w * 0.5
      var cy = h * 0.5
      var R = Math.min(w, h) * 0.445
      var t = core.animTime
      var lvl = core.smoothLevel
      var pal = palette()
      var breathe = 0.5 + 0.5 * Math.sin(t * 1.85)
      var isCompact = core.compact
      var st = core.visualStatus

      // 1. Breathing neon reactor halo
      var haloR = R * (1.12 + 0.06 * breathe + lvl * 0.13)
      var haloGrad = ctx.createRadialGradient(cx, cy, R * 0.05, cx, cy, haloR)
      haloGrad.addColorStop(0.0, hexRgba(pal.primary, isCompact ? 0.34 : 0.38))
      haloGrad.addColorStop(0.45, hexRgba(pal.secondary, 0.16))
      haloGrad.addColorStop(0.80, hexRgba(pal.tertiary, 0.05))
      haloGrad.addColorStop(1.0, "rgba(0,0,0,0)")
      ctx.fillStyle = haloGrad
      ctx.beginPath()
      ctx.arc(cx, cy, haloR, 0, Math.PI * 2)
      ctx.fill()

      // 2. Dark skeletal instrument chassis
      var backGrad = ctx.createRadialGradient(cx, cy, R * 0.05, cx, cy, R * 0.89)
      backGrad.addColorStop(0.0, "rgba(13, 22, 36, 0.96)")
      backGrad.addColorStop(0.74, "rgba(7, 12, 20, 0.97)")
      backGrad.addColorStop(1.0, "rgba(4, 8, 14, 0.99)")
      ctx.fillStyle = backGrad
      ctx.beginPath()
      ctx.arc(cx, cy, R * 0.89, 0, Math.PI * 2)
      ctx.fill()

      ctx.beginPath()
      ctx.arc(cx, cy, R * 0.89, 0, Math.PI * 2)
      ctx.strokeStyle = hexRgba(pal.metal, 0.42)
      ctx.lineWidth = isCompact ? 1.3 : 1.8
      ctx.stroke()

      // 3. Perimeter: 3 flush servo-locked shutter doors
      drawShutterGate(ctx, cx, cy, R, -1.25, 1.05, core.gateVal[0], pal, isCompact)
      drawShutterGate(ctx, cx, cy, R,  0.65, 1.35, core.gateVal[1], pal, isCompact)
      drawShutterGate(ctx, cx, cy, R,  3.25, 1.05, core.gateVal[2], pal, isCompact)

      // 4. Involute gear pair + slider-crank hydraulic cylinder
      if (!isCompact) {
        var m = R * 0.0172
        var z1 = 12
        var z2 = 18
        var rp1 = 0.5 * m * z1
        var rp2 = 0.5 * m * z2
        var meshDist = rp1 + rp2

        var g1x = cx + R * 0.65
        var g1y = cy + R * 0.10
        var phi12 = 2.14
        var g2x = g1x + Math.cos(phi12) * meshDist
        var g2y = g1y + Math.sin(phi12) * meshDist

        drawMachinedLink(ctx, cx + R * 0.85, cy + R * 0.05, g1x, g1y, 4.4, 4.0, hexRgba(pal.bodyDark, 0.94), hexRgba(pal.metal, 0.45), "rgba(0,0,0,0.5)", pal.metal)
        drawMachinedLink(ctx, g1x, g1y, g2x, g2y, 3.8, 4.2, hexRgba(pal.bodyDark, 0.92), hexRgba(pal.metal, 0.36), "rgba(0,0,0,0.5)", pal.metal)

        ctx.beginPath()
        ctx.arc(g1x, g1y, rp1 * 0.68, 0, Math.PI * 2)
        ctx.fillStyle = hexRgba(pal.tertiary, 0.14 + Math.min(0.32, Math.abs(core.motorVel) * 0.14))
        ctx.fill()

        var ang1 = core.driverAngle
        var ang2 = phi12 + Math.PI - (Math.PI / z2) + (z1 / z2) * (phi12 - ang1)

        drawInvoluteSpurGear(ctx, g2x, g2y, m, z2, ang2, hexRgba(pal.secondary, 0.94), hexRgba(pal.bodyDark, 0.97), hexRgba(pal.bodyMid, 0.97), pal.coreHot, 1.2, 5)
        drawInvoluteSpurGear(ctx, g1x, g1y, m, z1, ang1, hexRgba(pal.primary, 0.96), hexRgba(pal.bodyDark, 0.97), hexRgba(pal.bodyMid, 0.97), pal.coreHot, 1.2, 0)

        var crankR = rp2 * 0.62
        var crankX = g2x + Math.cos(ang2) * crankR
        var crankY = g2y + Math.sin(ang2) * crankR

        var cylBaseX = cx - R * 0.58
        var cylBaseY = cy + R * 0.58
        var bLen = R * 0.38
        var bH = R * 0.145
        var rodExt = R * 0.14
        var conRodLen = R * 0.52

        var dyC = crankY - cylBaseY
        var dxRoot = Math.sqrt(Math.max(1.0, conRodLen * conRodLen - dyC * dyC))
        var clevisX = Math.max(cylBaseX + bLen + 6, Math.min(cylBaseX + bLen + rodExt - 2, crankX - dxRoot))
        var clevisY = cylBaseY
        var pistonLocalX = Math.max(R * 0.08, Math.min(bLen - 8, (clevisX - cylBaseX) - rodExt))
        var compression = Math.max(0.0, Math.min(1.0, 1.0 - (pistonLocalX - R * 0.08) / (bLen - R * 0.08 - 8)))

        ctx.beginPath()
        ctx.moveTo(cylBaseX - 3, cylBaseY)
        ctx.lineTo(cx - R * 0.60, cy + R * 0.44)
        ctx.lineTo(cx - R * 0.27, cy + R * 0.24)
        ctx.strokeStyle = hexRgba(pal.bodyMid, 0.95)
        ctx.lineWidth = 5.0
        ctx.lineJoin = "round"
        ctx.stroke()
        ctx.strokeStyle = hexRgba(pal.tertiary, 0.42 + compression * 0.58)
        ctx.lineWidth = 1.8 + compression * 1.1
        ctx.stroke()

        ctx.save()
        ctx.translate(cylBaseX, cylBaseY)
        ctx.fillStyle = hexRgba(pal.bodyDark, 0.97)
        ctx.strokeStyle = hexRgba(pal.metal, 0.86)
        ctx.lineWidth = 1.4
        ctx.fillRect(0, -bH * 0.5, bLen, bH)
        ctx.strokeRect(0, -bH * 0.5, bLen, bH)

        ctx.fillStyle = hexRgba(pal.bodyMid, 0.97)
        ctx.fillRect(-4, -bH * 0.62, 6, bH * 1.24)
        ctx.strokeRect(-4, -bH * 0.62, 6, bH * 1.24)
        ctx.fillRect(bLen - 2, -bH * 0.58, 5, bH * 1.16)
        ctx.strokeRect(bLen - 2, -bH * 0.58, 5, bH * 1.16)
        ctx.fillRect(bLen + 3, -4.5, 4.5, 9.0)
        ctx.strokeRect(bLen + 3, -4.5, 4.5, 9.0)

        var fluidW = Math.max(4, pistonLocalX - 4)
        var flGrad = ctx.createLinearGradient(2, 0, fluidW, 0)
        flGrad.addColorStop(0.0, hexRgba(pal.tertiary, 0.35 + compression * 0.60))
        flGrad.addColorStop(1.0, hexRgba(pal.primary, 0.65 + compression * 0.35))
        ctx.fillStyle = flGrad
        ctx.fillRect(3, -bH * 0.36, fluidW, bH * 0.72)

        ctx.fillStyle = hexRgba(pal.bodyMid, 0.98)
        ctx.strokeStyle = pal.coreHot
        ctx.lineWidth = 1.2
        ctx.fillRect(pistonLocalX - 4, -bH * 0.44, 8, bH * 0.88)
        ctx.strokeRect(pistonLocalX - 4, -bH * 0.44, 8, bH * 0.88)

        var clevisLocalX = clevisX - cylBaseX
        ctx.fillStyle = hexRgba(pal.coreHot, 0.92)
        ctx.fillRect(pistonLocalX + 4, -2.0, clevisLocalX - (pistonLocalX + 4), 4.0)
        ctx.strokeStyle = hexRgba(pal.primary, 0.85)
        ctx.lineWidth = 0.9
        ctx.strokeRect(pistonLocalX + 4, -2.0, clevisLocalX - (pistonLocalX + 4), 4.0)
        ctx.restore()

        drawMachinedLink(
          ctx, crankX, crankY, clevisX, clevisY,
          4.3, 3.8,
          hexRgba(pal.bodyMid, 0.98),
          hexRgba(pal.primary, 0.95),
          "rgba(4,8,15,0.82)",
          pal.coreHot
        )
      }

      // 5. Scalloped 3-notch cam + bell-crank rocker + coil spring + micro-switch relay
      if (!isCompact) {
        var camX = cx - R * 0.47
        var camY = cy - R * 0.34
        var camBaseR = R * 0.19

        drawMachinedLink(ctx, cx - R * 0.79, cy - R * 0.38, camX, camY, 4.5, 4.0, hexRgba(pal.bodyDark, 0.94), hexRgba(pal.metal, 0.42), "rgba(0,0,0,0.5)", pal.metal)

        ctx.save()
        ctx.translate(camX, camY)
        ctx.rotate(core.camAngle)
        ctx.beginPath()
        var cSteps = 72
        for (var cs = 0; cs <= cSteps; cs++) {
          var ca = (cs * Math.PI * 2) / cSteps
          var modA = ((ca % (Math.PI * 2 / 3)) + (Math.PI * 2 / 3)) % (Math.PI * 2 / 3)
          var notch = (modA < 0.36) ? -Math.sin((modA / 0.36) * Math.PI) * R * 0.052 : 0.0
          var cr = camBaseR + notch
          var vx = Math.cos(ca) * cr, vy = Math.sin(ca) * cr
          if (cs === 0) ctx.moveTo(vx, vy)
          else ctx.lineTo(vx, vy)
        }
        ctx.closePath()
        var camGrad = ctx.createRadialGradient(-5, -5, 2, 0, 0, camBaseR)
        camGrad.addColorStop(0.0, hexRgba(pal.bodyMid, 0.97))
        camGrad.addColorStop(1.0, hexRgba(pal.bodyDark, 0.97))
        ctx.fillStyle = camGrad
        ctx.fill()
        ctx.strokeStyle = hexRgba(pal.secondary, 0.94)
        ctx.lineWidth = 1.55
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(0, 0, camBaseR * 0.56, 0.4, 3.8, false)
        ctx.arc(0, 0, camBaseR * 0.32, 3.8, 0.4, true)
        ctx.closePath()
        ctx.fillStyle = "rgba(5,9,16,0.88)"
        ctx.fill()
        ctx.strokeStyle = hexRgba(pal.primary, 0.55)
        ctx.lineWidth = 1.0
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, 3.8, 0, Math.PI * 2)
        ctx.fillStyle = pal.bodyDark
        ctx.fill()
        ctx.strokeStyle = pal.coreHot
        ctx.lineWidth = 1.2
        ctx.stroke()
        ctx.restore()

        var contactWorldA = -0.25
        var localA = ((contactWorldA - core.camAngle) % (Math.PI * 2 / 3) + (Math.PI * 2 / 3)) % (Math.PI * 2 / 3)
        var dropDepth = (localA < 0.36) ? Math.sin((localA / 0.36) * Math.PI) : 0.0
        var rollerR = 4.0
        var contactR = camBaseR - dropDepth * R * 0.052 + rollerR
        var folX = camX + Math.cos(contactWorldA) * contactR
        var folY = camY + Math.sin(contactWorldA) * contactR

        var rkPivX = cx - R * 0.06
        var rkPivY = cy - R * 0.68

        var relX = cx + R * 0.08, relY = cy - R * 0.56
        ctx.beginPath()
        ctx.moveTo(relX, relY + 5)
        ctx.lineTo(relX, cy - R * 0.44)
        ctx.lineTo(cx + R * 0.01, cy - R * 0.35)
        ctx.strokeStyle = hexRgba(pal.bodyMid, 0.96)
        ctx.lineWidth = 4.4
        ctx.lineJoin = "round"
        ctx.stroke()
        ctx.strokeStyle = hexRgba(dropDepth > 0.35 ? pal.coreHot : pal.primary, 0.35 + dropDepth * 0.65)
        ctx.lineWidth = 1.6 + dropDepth * 1.1
        ctx.stroke()

        var plungH = 5.5 - dropDepth * 3.5
        ctx.fillStyle = dropDepth > 0.35 ? pal.coreHot : pal.tertiary
        ctx.fillRect(relX - 2.0, relY - 5 - plungH, 4.0, plungH + 1)

        ctx.fillStyle = hexRgba(pal.bodyDark, 0.98)
        ctx.strokeStyle = dropDepth > 0.35 ? pal.coreHot : hexRgba(pal.metal, 0.84)
        ctx.lineWidth = 1.25
        ctx.fillRect(relX - 8, relY - 5, 16, 10)
        ctx.strokeRect(relX - 8, relY - 5, 16, 10)
        ctx.beginPath()
        ctx.arc(relX, relY, 2.2, 0, Math.PI * 2)
        ctx.fillStyle = dropDepth > 0.35 ? pal.coreHot : hexRgba(pal.primary, 0.58)
        ctx.fill()

        drawMachinedLink(
          ctx, rkPivX, rkPivY, folX, folY,
          5.0, 3.5,
          hexRgba(pal.bodyMid, 0.97),
          dropDepth > 0.38 ? pal.coreHot : hexRgba(pal.primary, 0.94),
          hexRgba(pal.secondary, 0.55),
          pal.coreHot
        )

        ctx.beginPath()
        ctx.arc(folX, folY, rollerR, 0, Math.PI * 2)
        ctx.fillStyle = hexRgba(pal.bodyDark, 0.96)
        ctx.fill()
        ctx.strokeStyle = dropDepth > 0.38 ? pal.coreHot : pal.tertiary
        ctx.lineWidth = 1.6
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(folX, folY, 1.7, 0, Math.PI * 2)
        ctx.fillStyle = pal.coreHot
        ctx.fill()

        var armDir = Math.atan2(folY - rkPivY, folX - rkPivX)
        var tailX = rkPivX - Math.cos(armDir + 0.58) * R * 0.18
        var tailY = rkPivY - Math.sin(armDir + 0.58) * R * 0.18
        drawMachinedLink(
          ctx, rkPivX, rkPivY, tailX, tailY,
          4.5, 2.8,
          hexRgba(pal.bodyDark, 0.96),
          hexRgba(pal.tertiary, 0.92),
          hexRgba(pal.primary, 0.50),
          pal.coreHot
        )

        var spAncX = cx + R * 0.24
        var spAncY = cy - R * 0.74
        ctx.beginPath()
        ctx.moveTo(tailX, tailY)
        var coils = 7
        var sdx = spAncX - tailX, sdy = spAncY - tailY
        var slen = Math.sqrt(sdx * sdx + sdy * sdy)
        var nx = -sdy / Math.max(1, slen), ny = sdx / Math.max(1, slen)
        for (var ci2 = 1; ci2 < coils; ci2++) {
          var f = ci2 / coils
          var side = (ci2 % 2 === 0 ? 1 : -1) * 3.2
          ctx.lineTo(tailX + sdx * f + nx * side, tailY + sdy * f + ny * side)
        }
        ctx.lineTo(spAncX, spAncY)
        ctx.strokeStyle = hexRgba(pal.metal, 0.88)
        ctx.lineWidth = 1.3
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(spAncX, spAncY, 2.6, 0, Math.PI * 2)
        ctx.fillStyle = pal.metal
        ctx.fill()
      }

      // 6. 2 dedicated corridor caliper clamps
      drawCorridorCaliper(ctx, cx, cy, R, -0.64, core.clawVal[0], core.clawSpark[0], pal, isCompact)
      drawCorridorCaliper(ctx, cx, cy, R,  2.93, core.clawVal[1], core.clawSpark[1], pal, isCompact)

      // 7. State-specific energy overlays
      if (st === "listening") {
        var barCount = isCompact ? 18 : 40
        for (var bi = 0; bi < barCount; bi++) {
          var ba = (bi * Math.PI * 2) / barCount
          var env = 0.22 + 0.78 * Math.abs(Math.sin(t * 11.7 + bi * 0.94) * Math.cos(t * 6.1 - bi * 0.39))
          var blen = R * (0.04 + lvl * 0.17 * env)
          var br0 = R * 0.97
          ctx.beginPath()
          ctx.moveTo(cx + Math.cos(ba) * br0, cy + Math.sin(ba) * br0)
          ctx.lineTo(cx + Math.cos(ba) * (br0 + blen), cy + Math.sin(ba) * (br0 + blen))
          ctx.strokeStyle = (bi % 3 === 0) ? pal.secondary : pal.primary
          ctx.lineWidth = isCompact ? 1.4 : 2.1
          ctx.lineCap = "round"
          ctx.stroke()
        }
        for (var ri = 0; ri < 2; ri++) {
          var rph = (t * 1.15 + ri * 0.5) % 1.0
          var rr = R * (0.92 - rph * 0.54)
          ctx.beginPath()
          ctx.arc(cx, cy, rr, 0, Math.PI * 2)
          ctx.strokeStyle = hexRgba(pal.primary, Math.sin(rph * Math.PI) * 0.52)
          ctx.lineWidth = 1.5
          ctx.stroke()
        }
      } else if (st === "thinking" || st === "transcribing") {
        var scanArcs = [
          { r: R * 1.03, s: t * 4.4, l: 1.35, c: pal.primary, lw: isCompact ? 1.8 : 2.8 },
          { r: R * 1.03, s: t * 4.4 + 2.4, l: 0.65, c: pal.secondary, lw: isCompact ? 1.6 : 2.4 },
          { r: R * 0.52, s: -t * 6.5, l: 0.95, c: pal.tertiary, lw: isCompact ? 1.2 : 1.9 }
        ]
        for (var ai = 0; ai < scanArcs.length; ai++) {
          var sc = scanArcs[ai]
          ctx.beginPath()
          ctx.arc(cx, cy, sc.r, sc.s, sc.s + sc.l)
          ctx.strokeStyle = sc.c
          ctx.lineWidth = sc.lw
          ctx.lineCap = "round"
          ctx.stroke()
        }
      } else if (st === "speaking") {
        var pts = isCompact ? 48 : 96
        for (var wl = 0; wl < 2; wl++) {
          ctx.beginPath()
          var wr = R * (wl === 0 ? 1.02 : 0.62)
          var wamp = R * (wl === 0 ? 0.090 : 0.068) * (0.55 + lvl * 0.95)
          for (var wp = 0; wp <= pts; wp++) {
            var wa = (wp * Math.PI * 2) / pts
            var mod = (
              0.45 * Math.sin(wa * (wl === 0 ? 5 : 3) + t * (wl === 0 ? 7.8 : -6.2))
              + 0.35 * Math.cos(wa * (wl === 0 ? 9 : 7) - t * 11.4 + wl * 1.7)
              + 0.20 * Math.sin(wa * 13 + t * 4.5)
            )
            var rNow = wr + wamp * mod
            var wx = cx + Math.cos(wa) * rNow, wy = cy + Math.sin(wa) * rNow
            if (wp === 0) ctx.moveTo(wx, wy)
            else ctx.lineTo(wx, wy)
          }
          ctx.closePath()
          ctx.strokeStyle = wl === 0 ? pal.primary : pal.secondary
          ctx.lineWidth = wl === 0 ? (isCompact ? 1.8 : 2.5) : (isCompact ? 1.3 : 1.8)
          ctx.stroke()
        }
      }

      // 8. Central 7-blade iris collar + ferrofluid core
      var irisOuterR = R * 0.34
      var apertureR = R * (0.105 + core.irisOpen * 0.15)

      for (var lg = 0; lg < 3; lg++) {
        var la = core.collarAngle + lg * (Math.PI * 2 / 3)
        ctx.beginPath()
        ctx.arc(cx, cy, irisOuterR + (isCompact ? 3.0 : 5.0), la - 0.17, la + 0.17, false)
        ctx.arc(cx, cy, irisOuterR - 1.0, la + 0.17, la - 0.17, true)
        ctx.closePath()
        ctx.fillStyle = hexRgba(pal.bodyMid, 0.97)
        ctx.fill()
        ctx.strokeStyle = hexRgba(pal.coreHot, 0.90)
        ctx.lineWidth = isCompact ? 1.0 : 1.3
        ctx.stroke()
      }

      ctx.beginPath()
      ctx.arc(cx, cy, irisOuterR, 0, Math.PI * 2)
      ctx.fillStyle = "rgba(6, 11, 20, 0.95)"
      ctx.fill()
      ctx.strokeStyle = hexRgba(pal.primary, 0.92)
      ctx.lineWidth = isCompact ? 1.5 : 2.1
      ctx.stroke()

      var coreGrad = ctx.createRadialGradient(cx, cy, 1, cx, cy, irisOuterR * 0.94)
      coreGrad.addColorStop(0.0, pal.coreHot)
      coreGrad.addColorStop(0.32, hexRgba(pal.primary, 0.95))
      coreGrad.addColorStop(0.68, hexRgba(pal.secondary, 0.50))
      coreGrad.addColorStop(1.0, "rgba(0,0,0,0)")
      ctx.fillStyle = coreGrad
      ctx.beginPath()
      var cPts = 36
      for (var cp = 0; cp <= cPts; cp++) {
        var ca = (cp * Math.PI * 2) / cPts
        var morph = 1.0 + 0.14 * Math.sin(ca * 3 + core.shimmerPhase) + 0.09 * Math.cos(ca * 5 - core.shimmerPhase * 1.4)
        var cr = apertureR * 1.28 * morph
        var cpx = cx + Math.cos(ca) * cr, cpy = cy + Math.sin(ca) * cr
        if (cp === 0) ctx.moveTo(cpx, cpy)
        else ctx.lineTo(cpx, cpy)
      }
      ctx.closePath()
      ctx.fill()

      var blades = 7
      for (var ib = 0; ib < blades; ib++) {
        var a0 = core.collarAngle + (ib * Math.PI * 2) / blades
        var aNext = core.collarAngle + ((ib + 1) * Math.PI * 2) / blades
        var curl = 0.62 + (1.0 - core.irisOpen) * 0.85
        var bMidA = a0 + 0.52
        var bMidR = (irisOuterR + apertureR) * 0.52

        ctx.beginPath()
        ctx.arc(cx, cy, irisOuterR * 0.95, a0, aNext, false)
        ctx.quadraticCurveTo(
          cx + Math.cos(bMidA + 0.32) * bMidR, cy + Math.sin(bMidA + 0.32) * bMidR,
          cx + Math.cos(aNext + curl) * apertureR, cy + Math.sin(aNext + curl) * apertureR
        )
        ctx.arc(cx, cy, apertureR, aNext + curl, a0 + curl, true)
        ctx.quadraticCurveTo(
          cx + Math.cos(bMidA) * bMidR, cy + Math.sin(bMidA) * bMidR,
          cx + Math.cos(a0) * (irisOuterR * 0.95), cy + Math.sin(a0) * (irisOuterR * 0.95)
        )
        ctx.closePath()
        ctx.fillStyle = hexRgba(pal.bodyDark, 0.74)
        ctx.fill()
        ctx.strokeStyle = hexRgba(pal.primary, 0.85)
        ctx.lineWidth = isCompact ? 1.0 : 1.4
        ctx.stroke()
      }

      ctx.beginPath()
      ctx.arc(cx, cy, apertureR, 0, Math.PI * 2)
      ctx.strokeStyle = hexRgba(pal.coreHot, 0.94)
      ctx.lineWidth = isCompact ? 1.1 : 1.6
      ctx.stroke()

      if (core.handsFree && !isCompact) {
        ctx.beginPath()
        ctx.arc(cx, cy - R * 0.90, 3.8, 0, Math.PI * 2)
        ctx.fillStyle = "#1ef2a6"
        ctx.fill()
      }
    }
  }
}
