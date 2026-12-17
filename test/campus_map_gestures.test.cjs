// Run with node --test test/campus_map_gestures.test.cjs (no dependencies).
const { test } = require('node:test')
const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { join } = require('node:path')
const { runInNewContext } = require('node:vm')

const html = readFileSync(join(__dirname, '../assets/map/campus3d.html'), 'utf8')
const handlers = html.slice(html.indexOf('function move('), html.indexOf('canvas.onwheel='))

function map(touch) {
  const canvas = { setPointerCapture() {}, addEventListener(type, fn) { this[type] = fn } }
  if (touch) canvas.ontouchstart = null
  const moves = []
  const noop = () => {}
  const env = { canvas, hideList: noop, collapsePicker: noop, invalidate: noop,
    window: {addEventListener: noop}, document: {addEventListener: noop} }
  runInNewContext(handlers, env)
  env.move = (from, to, scale, angle) => moves.push([to[0]-from[0], to[1]-from[1], scale, angle])
  const send = (type, ...points) => canvas[type]({
    type, targetTouches: points.map(([identifier, clientX, clientY]) => ({identifier, clientX, clientY}))
  })
  return { canvas, moves, send }
}

for (const end of ['touchend', 'touchcancel']) {
  test(end + ' resets the drag anchor to the surviving contact', () => {
    const { send, moves } = map(true)
    send('touchstart', [3, 20, 50], [8, 120, 50])
    send('touchmove', [8, 170, 50], [3, 20, 50])
    send(end, [8, 171, 52])
    send('touchmove', [8, 175, 57])
    assert.deepEqual(moves, [[25, 0, 1.5, 0], [4, 5, 1, 0]])
  })
}

test('missing end and replaced finger never compare unrelated coordinates', () => {
  const { send, moves } = map(true)
  send('touchstart', [1, 20, 50], [2, 120, 50])
  send('touchmove', [1, 25, 45])
  send('touchmove', [4, 240, 45])
  send('touchmove', [4, 241, 40])
  assert.deepEqual(moves, [[1, -5, 1, 0]])
})

test('lost capture drops only the released pointer on pointer-only devices', () => {
  const { canvas, moves } = map(false)
  canvas.onpointerdown({pointerId: 5, clientX: 20, clientY: 50})
  canvas.onpointerdown({pointerId: 7, clientX: 150, clientY: 50})
  canvas.onlostpointercapture({pointerId: 7})
  canvas.onpointermove({pointerId: 5, clientX: 21, clientY: 49})
  canvas.onpointerup({pointerId: 5})
  canvas.onpointermove({pointerId: 5, clientX: 78, clientY: 49})
  assert.deepEqual(moves, [[1, -1, 1, 0]])
})
