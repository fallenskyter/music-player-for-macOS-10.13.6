import Cocoa
import AVFoundation
import QuartzCore

class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var window: NSWindow!
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let eq = AVAudioUnitEQ(numberOfBands: 10)

    var tracks: [URL] = []
    var currentIndex = -1
    var currentFile: AVAudioFile?
    var currentURL: URL?
    var duration: Double = 0
    var elapsedBeforePause: Double = 0
    var token = 0
    var scrubbing = false
    var cache: [URL: Meta] = [:]
    let musicFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Music", isDirectory: true)
    var hidden = Set(UserDefaults.standard.stringArray(forKey: "hidden") ?? [])
    var loading: Set<URL> = []
    let metaQueue = DispatchQueue(label: "meta", qos: .utility)
    var playing = false
    var ticker: Timer?

    var recordView: VinylView!
    var coverView: NSImageView!
    var titleText: NSTextField!
    var artistText: NSTextField!
    var timeText: NSTextField!
    var progress: NSSlider!
    var playlist: NSTableView!
    var eqSliders: [NSSlider] = []
    var visualizer: SpectrumView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureAudio()
        makeWindow()
        NotificationCenter.default.addObserver(self, selector: #selector(audioDeviceChanged),
            name: .AVAudioEngineConfigurationChange, object: engine)
        let t = Timer(timeInterval: 0.05, target: self, selector: #selector(refreshUI), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        ticker = t
        let saved = UserDefaults.standard.stringArray(forKey: "playlist") ?? []
        tracks = saved.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        playlist.reloadData()
        scanFolder()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { return true }

    // Новые файлы появляются, когда вы возвращаетесь в окно плеера.
    func applicationDidBecomeActive(_ notification: Notification) {
        if playlist != nil { scanFolder() }
    }

    func scanFolder() {
        let fm = FileManager.default
        try? fm.createDirectory(at: musicFolder, withIntermediateDirectories: true, attributes: nil)
        var found: [URL] = []
        if let e = fm.enumerator(at: musicFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let file as URL in e where ["mp3", "m4a", "aac", "wav", "aiff", "aif"].contains(file.pathExtension.lowercased()) {
                found.append(URL(fileURLWithPath: file.path))
            }
        }
        found.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        tracks = tracks.filter { fm.fileExists(atPath: $0.path) }
        let known = Set(tracks.map { $0.path })
        tracks += found.filter { !known.contains($0.path) && !hidden.contains($0.path) }
        save()
        playlist.reloadData()
        if let url = currentURL, let i = tracks.index(of: url) {
            currentIndex = i
            playlist.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        } else if !tracks.isEmpty {
            selectTrack(0, autoplay: false)
        } else {
            clearSelection()
        }
    }

    func clearSelection() {
        stop()
        currentIndex = -1
        currentURL = nil
        currentFile = nil
        duration = 0
        titleText.stringValue = "Choose a track"
        artistText.stringValue = "Добавьте песни в Документы/Music"
        coverView.image = NSImage(named: NSImage.multipleDocumentsName)
        timeText.stringValue = "00:00  /  00:00"
    }

    @objc func openFolder() { NSWorkspace.shared.open(musicFolder) }

    func applicationWillTerminate(_ notification: Notification) {
        ticker?.invalidate()
        player.stop()
        engine.stop()
    }

    func configureAudio() {
        engine.attach(player)
        engine.attach(eq)
        let frequencies: [Float] = [60, 120, 250, 500, 1000, 2000, 4000, 8000, 12000, 16000]
        for i in 0..<eq.bands.count {
            eq.bands[i].filterType = .parametric
            eq.bands[i].frequency = frequencies[i]
            eq.bands[i].bandwidth = 1
            eq.bands[i].gain = 0
            eq.bands[i].bypass = false
        }
        connectGraph(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!)
    }

    func makeWindow() {
        let frame = NSRect(x: 0, y: 0, width: 1080, height: 760)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "Fallen Player"
        window.center()
        window.isReleasedWhenClosed = false

        let root = NSView(frame: frame)
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedWhite: 0.035, alpha: 1).cgColor
        window.contentView = root

        let panel = NSView(frame: NSRect(x: 22, y: 22, width: 1036, height: 716))
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor(calibratedWhite: 0.91, alpha: 1).cgColor
        panel.layer?.cornerRadius = 24
        root.addSubview(panel)

        panel.addSubview(PixelTitle(frame: NSRect(x: 30, y: 672, width: 400, height: 28)))
        addLabel("MUSIC2D STYLE  /  LOCAL MUSIC", frame: NSRect(x: 30, y: 651, width: 250, height: 14),
                 size: 9, color: .darkGray, bold: false, to: panel)

        let add = makeButton("＋ Add music", frame: NSRect(x: 830, y: 666, width: 150, height: 32),
                             target: self, action: #selector(addTracks))
        panel.addSubview(add)

        panel.addSubview(makeButton("Music folder", frame: NSRect(x: 665, y: 666, width: 150, height: 32), target: self, action: #selector(openFolder)))

        // Left side: turntable, separate album artwork and transport.
        recordView = VinylView(frame: NSRect(x: 55, y: 300, width: 390, height: 330))
        panel.addSubview(recordView)

        coverView = NSImageView(frame: NSRect(x: 485, y: 420, width: 150, height: 150))
        coverView.imageScaling = .scaleProportionallyUpOrDown
        coverView.wantsLayer = true
        coverView.layer?.cornerRadius = 10
        coverView.layer?.masksToBounds = true
        coverView.layer?.borderWidth = 1
        coverView.layer?.borderColor = NSColor(calibratedWhite: 0.65, alpha: 1).cgColor
        coverView.image = NSImage(named: NSImage.multipleDocumentsName)
        panel.addSubview(coverView)

        titleText = addLabel("Choose a track", frame: NSRect(x: 655, y: 530, width: 345, height: 34),
                             size: 25, color: .black, bold: true, to: panel)
        artistText = addLabel("Your music collection", frame: NSRect(x: 657, y: 505, width: 330, height: 20),
                              size: 12, color: .darkGray, bold: false, to: panel)

        visualizer = SpectrumView(frame: NSRect(x: 485, y: 376, width: 500, height: 40))
        panel.addSubview(visualizer)

        progress = NSSlider(value: 0, minValue: 0, maxValue: 1, target: self, action: #selector(seek(_:)))
        progress.frame = NSRect(x: 485, y: 350, width: 500, height: 20)
        panel.addSubview(progress)
        timeText = addLabel("00:00  /  00:00", frame: NSRect(x: 485, y: 329, width: 180, height: 17),
                            size: 10, color: .darkGray, bold: false, to: panel)

        let controls: [(String, Selector, CGFloat)] = [
            ("|◀", #selector(previousTrack), 48), ("▶", #selector(play), 54),
            ("Ⅱ", #selector(pause), 48), ("■", #selector(stop), 48), ("▶|", #selector(nextTrack), 48)
        ]
        var cx: CGFloat = 490
        for item in controls {
            panel.addSubview(makeButton(item.0, frame: NSRect(x: cx, y: 278, width: item.2, height: 38),
                                        target: self, action: item.1))
            cx += item.2 + 8
        }

        let volume = NSSlider(value: 0.8, minValue: 0, maxValue: 1, target: self, action: #selector(volumeChanged(_:)))
        volume.frame = NSRect(x: 830, y: 285, width: 155, height: 20)
        panel.addSubview(volume)
        player.volume = 0.8
        addLabel("VOL", frame: NSRect(x: 795, y: 287, width: 32, height: 16), size: 10, color: .black, bold: true, to: panel)
        let remove = makeButton("✕ Remove", frame: NSRect(x: 885, y: 244, width: 100, height: 26), target: self, action: #selector(removeTrack))
        remove.keyEquivalent = "\u{8}"
        panel.addSubview(remove)
        panel.addSubview(makeButton("EQ reset", frame: NSRect(x: 355, y: 240, width: 90, height: 26), target: self, action: #selector(resetEQ)))

        // Playlist on right lower area, rows include actual album artwork.
        addLabel("PLAYLIST", frame: NSRect(x: 655, y: 248, width: 180, height: 22),
                 size: 15, color: .black, bold: true, to: panel)
        let scroll = NSScrollView(frame: NSRect(x: 655, y: 62, width: 330, height: 174))
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        playlist = NSTableView(frame: scroll.bounds)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("song"))
        column.title = "TRACK"
        column.width = 315
        playlist.addTableColumn(column)
        playlist.headerView = nil
        playlist.rowHeight = 48
        playlist.delegate = self
        playlist.dataSource = self
        playlist.target = self
        playlist.action = #selector(rowClicked)
        playlist.backgroundColor = NSColor(calibratedWhite: 0.91, alpha: 1)
        scroll.documentView = playlist
        panel.addSubview(scroll)

        // Equalizer at lower left.
        addLabel("10-BAND EQUALIZER", frame: NSRect(x: 55, y: 245, width: 220, height: 18),
                 size: 12, color: .black, bold: true, to: panel)
        let captions = ["60", "120", "250", "500", "1k", "2k", "4k", "8k", "12k", "16k"]
        for i in 0..<10 {
            let slider = NSSlider(value: 0, minValue: -12, maxValue: 12, target: self, action: #selector(equalizerChanged(_:)))
            slider.isVertical = true
            slider.frame = NSRect(x: 55 + CGFloat(i) * 39, y: 95, width: 25, height: 130)
            slider.tag = i
            panel.addSubview(slider)
            eqSliders.append(slider)
            let caption = addLabel(captions[i], frame: NSRect(x: 48 + CGFloat(i) * 39, y: 77, width: 39, height: 14),
                                   size: 8, color: .darkGray, bold: false, to: panel)
            caption.alignment = .center
        }

        addLabel("VINYL SPINS WITHOUT ALBUM ART  •  COVER ART IS DISPLAYED BESIDE IT",
                 frame: NSRect(x: 55, y: 42, width: 650, height: 16),
                 size: 8, color: .darkGray, bold: false, to: panel)

        window.makeKeyAndOrderFront(nil)
    }

    @discardableResult
    func addLabel(_ text: String, frame: NSRect, size: CGFloat, color: NSColor,
                  bold: Bool, to parent: NSView) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.font = bold ? mono(size, true) : mono(size, false)
        label.textColor = color
        parent.addSubview(label)
        return label
    }

    func makeButton(_ title: String, frame: NSRect, target: AnyObject, action: Selector) -> NSButton {
        let button = SilverButton(title: title, target: target, action: action)
        button.frame = frame
        button.isBordered = false
        return button
    }

    @objc func addTracks() {
        let dialog = NSOpenPanel()
        dialog.allowedFileTypes = ["mp3", "m4a", "aac", "wav", "aiff"]
        dialog.allowsMultipleSelection = true
        dialog.canChooseDirectories = false
        if dialog.runModal() == .OK {
            for url in dialog.urls {
                hidden.remove(url.path)
                if !tracks.contains(url) { tracks.append(url) }
            }
            UserDefaults.standard.set(Array(hidden), forKey: "hidden")
            playlist.reloadData()
            save()
            if currentIndex < 0 && !tracks.isEmpty { selectTrack(0, autoplay: false) }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { return tracks.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("playlistCell")
        var cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
        if cell == nil {
            cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 315, height: 48))
            let art = NSImageView(frame: NSRect(x: 2, y: 4, width: 40, height: 40))
            art.imageScaling = .scaleProportionallyUpOrDown
            art.wantsLayer = true
            art.layer?.cornerRadius = 5
            art.layer?.masksToBounds = true
            cell!.addSubview(art)
            let name = NSTextField(labelWithString: "")
            name.frame = NSRect(x: 52, y: 24, width: 255, height: 18)
            name.font = NSFont.boldSystemFont(ofSize: 11)
            name.textColor = .black
            cell!.addSubview(name)
            let artist = NSTextField(labelWithString: "")
            artist.frame = NSRect(x: 52, y: 7, width: 255, height: 15)
            artist.font = NSFont.systemFont(ofSize: 9)
            artist.textColor = .darkGray
            cell!.addSubview(artist)
            cell!.identifier = identifier
            // Keep subviews in a predictable order: artwork, title, artist.
        }
        let url = tracks[row]
        if let art = cell!.subviews[0] as? NSImageView { art.image = meta(url).thumb ?? NSImage(named: NSImage.multipleDocumentsName) }
        if cell!.subviews.count > 1, let name = cell!.subviews[1] as? NSTextField {
            name.stringValue = meta(url).title
        }
        if cell!.subviews.count > 2, let artist = cell!.subviews[2] as? NSTextField {
            artist.stringValue = meta(url).artist
        }
        return cell
    }

    @objc func rowClicked() {
        if playlist.clickedRow >= 0 { selectTrack(playlist.clickedRow, autoplay: true) }
    }

    func selectTrack(_ index: Int, autoplay: Bool) {
        guard index >= 0 && index < tracks.count else { return }
        halt()
        currentIndex = index
        currentURL = tracks[index]
        elapsedBeforePause = 0
        duration = 0
        currentFile = nil
        playlist.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        playlist.scrollRowToVisible(index)
        showMeta()
        progress.doubleValue = 0
        do {
            let file = try AVAudioFile(forReading: tracks[index])
            currentFile = file
            duration = Double(file.length) / file.processingFormat.sampleRate
            if player.outputFormat(forBus: 0) != file.processingFormat { connectGraph(file.processingFormat) }
            if autoplay { play() }
        } catch {
            artistText.stringValue = "Cannot open this audio file"
        }
        timeText.stringValue = "00:00  /  \(format(duration))"
    }

    // Reconnect when sample rate or channel count differs (mono files would crash otherwise).
    func connectGraph(_ fmt: AVAudioFormat) {
        engine.stop()
        eq.removeTap(onBus: 0)
        engine.connect(player, to: eq, format: fmt)
        engine.connect(eq, to: engine.mainMixerNode, format: fmt)
        eq.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buffer, _ in
            let levels = Spectrum.levels(buffer)
            DispatchQueue.main.async { self?.visualizer?.feed(levels) }
        }
    }

    // Every stop bumps the token, so stale completion handlers are ignored.
    func halt() {
        token += 1
        player.stop()
        playing = false
        recordView?.setSpinning(false)
    }

    @objc func play() {
        guard !playing, let file = currentFile else { return }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            artistText.stringValue = "Playback error: \(error.localizedDescription)"
            return
        }
        token += 1
        let mine = token
        player.stop()
        var start = AVAudioFramePosition(elapsedBeforePause * file.processingFormat.sampleRate)
        if start < 0 || start >= file.length { start = 0; elapsedBeforePause = 0 }
        guard file.length > 0 else { return }
        player.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start), at: nil) { [weak self] in
            // Called when the data is consumed; wait for the tail to be heard.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let s = self, s.token == mine else { return }
                s.nextTrack()
            }
        }
        player.play()
        playing = true
        recordView.setSpinning(true)
    }

    @objc func pause() {
        guard playing else { return }
        elapsedBeforePause = currentElapsed()
        halt()
    }

    @objc func stop() {
        halt()
        elapsedBeforePause = 0
        recordView.reset()
        progress.doubleValue = 0
        timeText.stringValue = "00:00  /  \(format(duration))"
    }

    @objc func audioDeviceChanged(_ n: Notification) {
        DispatchQueue.main.async {
            guard let file = self.currentFile else { return }
            let resume = self.playing
            self.pause()
            self.connectGraph(file.processingFormat)
            if resume { self.play() }
        }
    }

    @objc func removeTrack() {
        let row = playlist.selectedRow
        guard row >= 0 && row < tracks.count else { return }
        let url = tracks.remove(at: row)
        cache[url] = nil
        // Файл на диске не удаляется, но и сам в список не вернётся.
        hidden.insert(url.path)
        UserDefaults.standard.set(Array(hidden), forKey: "hidden")
        save()
        playlist.reloadData()
        if row == currentIndex {
            stop()
            currentIndex = -1
            currentURL = nil
            currentFile = nil
            duration = 0
            if tracks.isEmpty {
                titleText.stringValue = "Choose a track"
                artistText.stringValue = "Your music collection"
                coverView.image = NSImage(named: NSImage.multipleDocumentsName)
                timeText.stringValue = "00:00  /  00:00"
            } else { selectTrack(min(row, tracks.count - 1), autoplay: false) }
        } else {
            if row < currentIndex { currentIndex -= 1 }
            playlist.selectRowIndexes(IndexSet(integer: currentIndex), byExtendingSelection: false)
        }
    }

    func save() { UserDefaults.standard.set(tracks.map { $0.path }, forKey: "playlist") }

    // Metadata is read once, off the main thread, and images are downscaled.
    func meta(_ url: URL) -> Meta {
        if let m = cache[url] { return m }
        let placeholder = Meta(title: url.deletingPathExtension().lastPathComponent, artist: "LOCAL AUDIO", thumb: nil, cover: nil)
        if loading.insert(url).inserted {
            metaQueue.async {
                let m = Meta.load(url, fallback: placeholder)
                DispatchQueue.main.async {
                    self.loading.remove(url)
                    guard let row = self.tracks.index(of: url) else { return }
                    self.cache[url] = m
                    self.playlist.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                    if url == self.currentURL { self.showMeta() }
                }
            }
        }
        return placeholder
    }

    func showMeta() {
        guard let url = currentURL else { return }
        let m = meta(url)
        titleText.stringValue = m.title
        artistText.stringValue = m.artist
        coverView.image = m.cover ?? NSImage(named: NSImage.multipleDocumentsName)
    }

    @objc func nextTrack() {
        guard !tracks.isEmpty else { return }
        selectTrack((currentIndex + 1) % tracks.count, autoplay: true)
    }

    @objc func previousTrack() {
        guard !tracks.isEmpty else { return }
        selectTrack((currentIndex - 1 + tracks.count) % tracks.count, autoplay: true)
    }

    func currentElapsed() -> Double {
        if playing, let node = player.lastRenderTime, let t = player.playerTime(forNodeTime: node) {
            return min(duration, elapsedBeforePause + max(0, Double(t.sampleTime) / t.sampleRate))
        }
        return elapsedBeforePause
    }

    @objc func seek(_ sender: NSSlider) {
        // Commit only on mouse release.
        if NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .leftMouseDragged {
            scrubbing = true
            return
        }
        scrubbing = false
        guard duration > 0 else { return }
        let resume = playing
        halt()
        elapsedBeforePause = min(sender.doubleValue * duration, max(0, duration - 0.2))
        if resume { play() }
    }

    @objc func volumeChanged(_ sender: NSSlider) { player.volume = sender.floatValue }

    @objc func resetEQ() {
        for (i, slider) in eqSliders.enumerated() { slider.doubleValue = 0; eq.bands[i].gain = 0 }
    }

    @objc func equalizerChanged(_ sender: NSSlider) {
        eq.bands[sender.tag].gain = Float(sender.doubleValue)
    }

    @objc func refreshUI() {
        if duration > 0 && !scrubbing {
            let elapsed = currentElapsed()
            progress.doubleValue = min(1, elapsed / duration)
            let text = "\(format(elapsed))  /  \(format(duration))"
            if timeText.stringValue != text { timeText.stringValue = text }
        }
        visualizer.tick(playing)
    }

    func format(_ seconds: Double) -> String {
        let value = max(0, Int(seconds))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

