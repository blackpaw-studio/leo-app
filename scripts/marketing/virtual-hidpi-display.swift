// Creates a 2x HiDPI virtual display (default 1440x900 pt = 2880x1800 px) with
// the private CGVirtualDisplay API, keeps it up while this process runs, and
// removes it on SIGINT/SIGTERM. Used only while capturing marketing shots on a
// host whose physical display is 1x. It never touches the physical displays.
//
//   swiftc -O scripts/marketing/virtual-hidpi-display.swift -o /tmp/vhidpi
//   /tmp/vhidpi [widthPt heightPt]     prints one line: "READY id=<n> x=<n> y=<n> w=<n> h=<n>"
//
// The classes are private, so they are reached through the ObjC runtime. If
// the API is missing or refuses the mode, the process prints the reason on
// stderr and exits non-zero (no fallback).
import CoreGraphics
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("virtual-hidpi-display: \(message)\n".utf8))
    exit(1)
}

func makeObject(_ className: String) -> NSObject {
    guard let cls = NSClassFromString(className) as? NSObject.Type else { fail("class \(className) not found") }
    return cls.init()
}

let args = CommandLine.arguments.dropFirst().compactMap { UInt32($0) }
let widthPt = args.count >= 2 ? args[0] : 1440
let heightPt = args.count >= 2 ? args[1] : 900

// Descriptor: the virtual panel's identity and its largest backing size (2x).
let descriptor = makeObject("CGVirtualDisplayDescriptor")
descriptor.setValue("Leo Capture", forKey: "name")
descriptor.setValue(widthPt * 2, forKey: "maxPixelsWide")
descriptor.setValue(heightPt * 2, forKey: "maxPixelsHigh")
descriptor.setValue(NSValue(size: CGSize(width: 330, height: 206)), forKey: "sizeInMillimeters")
descriptor.setValue(0x4C45, forKey: "vendorID")
descriptor.setValue(0x0001, forKey: "productID")
descriptor.setValue(0x0001, forKey: "serialNum")
descriptor.setValue(DispatchQueue.main, forKey: "queue")

// Mode: widthPt x heightPt points at 60 Hz; hiDPI settings make it 2x backed.
typealias InitMode = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> AnyObject?
guard let modeClass = NSClassFromString("CGVirtualDisplayMode") else { fail("class CGVirtualDisplayMode not found") }
let initModeSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
guard let modeAlloc = (modeClass as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
      let modeInit = class_getMethodImplementation(modeClass, initModeSel)
else { fail("CGVirtualDisplayMode has no initWithWidth:height:refreshRate:") }
guard let mode = unsafeBitCast(modeInit, to: InitMode.self)(modeAlloc, initModeSel, widthPt, heightPt, 60) else {
    fail("could not create a \(widthPt)x\(heightPt) mode")
}

let settings = makeObject("CGVirtualDisplaySettings")
settings.setValue(1, forKey: "hiDPI")
settings.setValue([mode], forKey: "modes")

guard let displayClass = NSClassFromString("CGVirtualDisplay"),
      let displayAlloc = (displayClass as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
else { fail("class CGVirtualDisplay not found") }
guard let display = displayAlloc.perform(NSSelectorFromString("initWithDescriptor:"), with: descriptor)?.takeUnretainedValue()
else { fail("CGVirtualDisplay refused the descriptor") }

typealias Apply = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
let applySel = NSSelectorFromString("applySettings:")
guard let applyImp = class_getMethodImplementation(displayClass, applySel),
      unsafeBitCast(applyImp, to: Apply.self)(display, applySel, settings)
else { fail("CGVirtualDisplay rejected the HiDPI \(widthPt)x\(heightPt) settings") }

guard let id = display.value(forKey: "displayID") as? UInt32, id != 0 else { fail("virtual display has no display id") }
let bounds = CGDisplayBounds(id)
print("READY id=\(id) x=\(Int(bounds.origin.x)) y=\(Int(bounds.origin.y)) w=\(Int(bounds.width)) h=\(Int(bounds.height))")
fflush(stdout)

// Releasing the CGVirtualDisplay object removes the screen, so exiting is enough.
let sources = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler { exit(0) }
    source.resume()
    return source
}
_ = (display, sources)
RunLoop.main.run()
