import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate

let menu = NSMenu()
let item = NSMenuItem()
menu.addItem(item)
let sub = NSMenu()
sub.addItem(withTitle: "Quit RetroWave Player", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.submenu = sub
app.mainMenu = menu

app.activate(ignoringOtherApps: true)
app.run()
