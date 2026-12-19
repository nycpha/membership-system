/**
 * Jest test environment that runs every test file in Node's main context
 * instead of a fresh vm context per file.
 *
 * The default jest-environment-node gives each file its own vm context, so
 * objects created by Node's built-in fetch API (the real next/server
 * Request/Response, see jest.setup.js) and by libraries such as ESLint's
 * RuleTester come from a different realm than the test code. They then fail
 * instanceof/toEqual/deep-equal checks despite being structurally identical.
 *
 * This replaces the jest-environment-node-single-context package, whose last
 * release targets Jest 29. It redirected Script#runInContext only, but Jest 30
 * compiles CommonJS modules with vm.compileFunction({ parsingContext }), so
 * under Jest 30 that package silently stopped sharing the context. Both entry
 * points are redirected here.
 */
const vm = require('node:vm')
const { default: NodeEnvironment } = require('jest-environment-node')
const { LegacyFakeTimers, ModernFakeTimers } = require('@jest/fake-timers')

/** vm contexts that should run code in the main context instead. */
const singleContexts = new WeakSet()

const origRunInContext = vm.Script.prototype.runInContext
vm.Script.prototype.runInContext = function runInContext(context, options) {
  if (singleContexts.has(context)) {
    return this.runInThisContext(options)
  }
  return origRunInContext.call(this, context, options)
}

const origCompileFunction = vm.compileFunction
vm.compileFunction = function compileFunction(code, params, options) {
  if (options && singleContexts.has(options.parsingContext)) {
    // Without a parsingContext the function is compiled in the main context.
    const mainContextOptions = { ...options }
    delete mainContextOptions.parsingContext
    return origCompileFunction.call(this, code, params, mainContextOptions)
  }
  return origCompileFunction.call(this, code, params, options)
}

// Same timer id <-> ref mapping jest-environment-node uses.
const timerIdToRef = (id) => ({
  id,
  ref() {
    return this
  },
  unref() {
    return this
  },
})
const timerRefToId = (timer) => timer?.id

class SingleContextNodeEnvironment extends NodeEnvironment {
  constructor(config, context) {
    super(config, context)

    // Share the real global object with every test file.
    this.global = global
    this.context = vm.createContext(global)
    singleContexts.add(this.context)

    // Re-create the fake timers against the shared global.
    this.fakeTimers = new LegacyFakeTimers({
      config: config.projectConfig,
      global,
      moduleMocker: this.moduleMocker,
      timerConfig: { idToRef: timerIdToRef, refToId: timerRefToId },
    })
    this.fakeTimersModern = new ModernFakeTimers({
      config: config.projectConfig,
      global,
    })
  }
}

module.exports = SingleContextNodeEnvironment
