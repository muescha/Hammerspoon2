//
//  HammerspoonJSONTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// `hammerspoonJSON(_:)` builds what Hammerspoon objects' `toJSON()` returns.
@Suite("hammerspoonJSON tests")
struct HammerspoonJSONTests {

    /// Puts `value` into the harness as `v`, so JS can look at it
    private func expose(_ value: JSValue?, in harness: JSTestHarness) {
        harness.context.setObject(value, forKeyedSubscript: "v" as NSString)
    }

    @Test("__type comes first, the fields in their order, __description last")
    func testKeyOrder() {
        let harness = JSTestHarness()
        let point = HSPoint(x: 1, y: 2)
        expose(point.hammerspoonJSON(["y": 2, "x": 1], in: harness.context), in: harness)
        #expect(harness.evalString("Object.keys(v).join(',')") == "__type,y,x,__description")
        #expect(harness.evalString("v.__type") == "HSPoint")
        #expect(harness.evalString("v.__description") == point.toString())
    }

    @Test("Without fields only the meta keys")
    func testMetaOnly() {
        let harness = JSTestHarness()
        expose(HSPoint(x: 1, y: 2).hammerspoonJSON(in: harness.context), in: harness)
        #expect(harness.evalString("JSON.stringify(v)") == "{\"__type\":\"HSPoint\",\"__description\":\"<HSPoint: (1.0, 2.0)>\"}")
    }

    @Test("A module's __type is its module name")
    func testModule() {
        let harness = JSTestHarness()
        let module = HSHashModule(engineID: UUID())
        expose(module.hammerspoonJSON(in: harness.context), in: harness)
        #expect(harness.evalString("v.__type") == "hs.hashing")
        #expect(harness.evalString("v.__description") == module.toString())
    }

    @Test("Field values become JS values; NSNull gives null")
    func testFieldValues() {
        let harness = JSTestHarness()
        expose(HSPoint(x: 0, y: 0).hammerspoonJSON(
            ["text": "a", "number": 1.5, "flag": true, "missing": NSNull(), "list": [1, 2], "nested": ["k": "v"]],
            in: harness.context), in: harness)
        #expect(harness.evalString("JSON.stringify(v, (k, x) => k.startsWith('__') ? undefined : x)")
                == "{\"text\":\"a\",\"number\":1.5,\"flag\":true,\"missing\":null,\"list\":[1,2],\"nested\":{\"k\":\"v\"}}")
    }

    @Test("Without a context there is no object")
    func testNoContext() {
        #expect(HSPoint(x: 0, y: 0).hammerspoonJSON(in: nil) == nil)
    }

    // MARK: - toJSON() through JSON.stringify

    @Test("Geometry types carry their fields between the meta keys", arguments: [
        ("new HSPoint(1, 2)", "{\"__type\":\"HSPoint\",\"x\":1,\"y\":2,\"__description\":\"<HSPoint: (1.0, 2.0)>\"}"),
        ("new HSSize(3, 4)", "{\"__type\":\"HSSize\",\"w\":3,\"h\":4,\"__description\":\"<HSSize: 3.0x4.0>\"}"),
        ("new HSRect(1, 2, 3, 4)", "{\"__type\":\"HSRect\",\"x\":1,\"y\":2,\"w\":3,\"h\":4,\"__description\":\"<HSRect: (1.0, 2.0) 3.0x4.0>\"}"),
    ])
    func testGeometryJSON(code: String, expected: String) {
        let harness = JSTestHarness()
        #expect(harness.evalString("JSON.stringify(\(code))") == expected)
    }

    @Test("hs.jsonData keeps only the data of a Hammerspoon object")
    func testJSONDataOfType() {
        let harness = JSTestHarness()
        harness.loadModuleRoot()
        #expect(harness.evalString("hs.jsonData(new HSRect(1, 2, 3, 4))") == "{\"x\":1,\"y\":2,\"w\":3,\"h\":4}")
    }

    @Test("A module and hs itself carry the meta keys")
    func testModuleAndRootJSON() {
        let module = JSTestHarness()
        module.loadModule(HSHashModule.self, as: "hashing")
        #expect(module.evalString("JSON.parse(JSON.stringify(hs.hashing)).__type") == "hs.hashing")

        let root = JSTestHarness()
        root.loadModuleRoot()
        #expect(root.evalString("JSON.stringify(hs)") == "{\"__type\":\"hs\",\"__description\":\"<hs: 0 modules loaded>\"}")
    }

    @Test("An application carries its fields in order")
    func testApplicationJSON() throws {
        let harness = JSTestHarness()
        harness.loadModule(HSApplicationModule.self, as: "application")
        let keys = try #require(harness.evalString("""
            (() => {
                const app = hs.application.frontmost()
                return app ? Object.keys(JSON.parse(JSON.stringify(app))).join(',') : 'none'
            })()
            """))
        try #require(keys != "none", "no frontmost application in the test host")
        #expect(keys == "__type,title,bundleID,pid,bundlePath,kind,isActive,isHidden,__description")
    }

    // MARK: - Own fields: engine types

    @Test("HSColor carries hex and r, g, b, a in 0…1, like HSColor.rgb")
    func testColorJSON() {
        let harness = JSTestHarness()
        #expect(harness.evalString("JSON.stringify(HSColor.rgb(1, 0, 0, 0.5))")
                == "{\"__type\":\"HSColor\",\"hex\":\"#FF0000\",\"r\":1,\"g\":0,\"b\":0,\"a\":0.5,\"__description\":\"<HSColor: #FF0000>\"}")
    }

    @Test("HSImage carries name, size and template")
    func testImageJSON() throws {
        let harness = JSTestHarness()
        let keys = try #require(harness.evalString("""
            (() => {
                const image = HSImage.fromSymbol('star')
                return image ? Object.keys(JSON.parse(JSON.stringify(image))).join(',') : 'none'
            })()
            """))
        try #require(keys != "none", "no SF Symbol 'star'")
        #expect(keys == "__type,name,size,template,__description")
        #expect(harness.evalString("JSON.parse(JSON.stringify(HSImage.fromSymbol('star'))).size.__type") == "HSSize")
    }

    @Test("HSString carries its value")
    func testStringJSON() {
        let harness = JSTestHarness()
        harness.context.setObject(HSString(value: "hi"), forKeyedSubscript: "v" as NSString)
        #expect(harness.evalString("JSON.stringify(v)") == "{\"__type\":\"HSString\",\"value\":\"hi\",\"__description\":\"<HSString: 'hi'>\"}")
    }

    // MARK: - Own fields: devices and services

    @Test("An audio device carries its fields in order")
    func testAudioDeviceJSON() throws {
        let harness = JSTestHarness()
        harness.loadModule(HSAudioDeviceModule.self, as: "audiodevice")
        let keys = try #require(harness.evalString("""
            (() => {
                const device = hs.audiodevice.defaultOutputDevice()
                return device ? Object.keys(JSON.parse(JSON.stringify(device))).join(',') : 'none'
            })()
            """))
        try #require(keys != "none", "no default output device in the test host")
        #expect(keys == "__type,id,name,uid,transportType,isInput,isOutput,volume,muted,sampleRate,__description")
    }

    // MARK: - Own fields: running objects

    @Test("A timer carries interval, repeats, running and nextTrigger")
    func testTimerJSON() {
        let harness = JSTestHarness()
        harness.loadModule(HSTimerModule.self, as: "timer")
        #expect(harness.evalString("""
            (() => {
                const timer = hs.timer.create(5, () => {})
                const json = JSON.parse(JSON.stringify(timer))
                timer.stop()
                return Object.keys(json).join(',') + ' ' + json.interval + ' ' + json.running
            })()
            """) == "__type,interval,repeats,running,nextTrigger,__description 5 false")
    }

    @Test("A task that hasn't started carries its fields with no termination yet")
    func testTaskJSON() {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")
        #expect(harness.evalString("""
            (() => {
                const json = JSON.parse(JSON.stringify(hs.task.create('/bin/echo', ['hi'])))
                return Object.keys(json).join(',') + ' ' + json.isRunning + ' ' + json.terminationStatus
            })()
            """) == "__type,pid,isRunning,workingDirectory,terminationStatus,terminationReason,__description false null")
    }

    @Test("A key event carries type, keyCode, flags, characters and buttonNumber")
    func testEventJSON() throws {
        let harness = JSTestHarness()
        harness.loadModule(HSEventTapModule.self, as: "eventtap")
        let keys = try #require(harness.evalString("""
            (() => {
                const event = hs.eventtap.makeKeyEvent('a', true)
                return event ? Object.keys(JSON.parse(JSON.stringify(event))).join(',') : 'none'
            })()
            """))
        try #require(keys != "none", "no key event could be made")
        #expect(keys == "__type,type,keyCode,flags,characters,buttonNumber,__description")
    }

    // MARK: - Own fields: modules with state

    @Test("Modules with state carry their fields", arguments: [
        ("appinfo", "__type,appName,version,build,bundleIdentifier,osVersion,pid,configPath,__description"),
        ("power", "__type,percentage,isCharging,powerSource,isLowPowerMode,thermalState,__description"),
        ("pasteboard", "__type,changeCount,__description"),
    ])
    func testModuleFields(module: String, keys: String) {
        let harness = JSTestHarness()
        switch module {
        case "appinfo": harness.loadModule(HSAppInfoModule.self, as: module)
        case "power": harness.loadModule(HSPowerModule.self, as: module)
        default: harness.loadModule(HSPasteboardModule.self, as: module)
        }
        #expect(harness.evalString("Object.keys(JSON.parse(JSON.stringify(hs.\(module)))).join(',')") == keys)
    }

    // MARK: - Own fields: handles with readable state

    @Test("Handles with readable state carry it", arguments: [
        ("httpserver", "hs.httpserver.create()", "__type,port,name,interface,__description"),
        ("network", "hs.network.reachabilityInternet()", "__type,status,statusString,__description"),
        ("canvas", "hs.canvas.create({ x: 0, y: 0, w: 10, h: 10 })", "__type,isShowing,elementCount,__description"),
    ])
    func testHandleFields(module: String, expression: String, keys: String) {
        let harness = JSTestHarness()
        switch module {
        case "httpserver": harness.loadModule(HSHTTPServerModule.self, as: module)
        case "network": harness.loadModule(HSNetworkModule.self, as: module)
        default: harness.loadModule(HSCanvasModule.self, as: module)
        }
        #expect(harness.evalString("Object.keys(JSON.parse(JSON.stringify(\(expression)))).join(',')") == keys)
    }
}
