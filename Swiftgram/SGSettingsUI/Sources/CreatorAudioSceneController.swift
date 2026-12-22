import AccountContext
import AVFoundation
import Display
import Speech
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore
import UIKit
import UniformTypeIdentifiers

final class CreatorAudioSceneController: UITableViewController, UIDocumentPickerDelegate {
    private let context: AccountContext
    private let accountId: Int64
    private let russian: Bool
    private let openChat: (EnginePeer) -> Void
    private var directory: URL?
    private var audio: URL?
    private var duration = 0.0
    private var clip = 0.0 ..< 0.0
    private var selectedCues: [CreatorAudioLine] {
        self.lines.filter { !$0.gift.isEmpty && self.clip.contains($0.time) }
    }
    private var words: [CreatorAudioWord] = []
    private var beats: [Double] = []
    private var lines: [CreatorAudioLine] = []
    private var pause = 0.45
    private var snap = true
    private var locale: Locale
    private var pack: String?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var requestToken = UUID()
    private var busy = false
    private let prepare = MetaDisposable()

    init(context: AccountContext, openChat: @escaping (EnginePeer) -> Void) {
        self.context = context
        self.accountId = context.account.peerId.id._internalGetInt64Value()
        let russian = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
        self.russian = russian
        self.locale = Locale(identifier: russian ? "ru-RU" : "en-US")
        self.openChat = openChat
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        self.task?.cancel()
        self.prepare.dispose()
        if let directory = self.directory { try? FileManager.default.removeItem(at: directory) }
    }

    private func tr(_ ru: String, _ en: String) -> String { self.russian ? ru : en }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.tr("Подарки под трек", "Gifts to music")
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.close))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.tr("Запустить", "Play"), style: .done, target: self, action: #selector(self.play))
        self.refresh()
    }

    @objc private func close() { self.dismiss(animated: true) }

    private func refresh() {
        self.navigationItem.rightBarButtonItem?.isEnabled = !self.busy && !self.selectedCues.isEmpty
        self.tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 7 : self.lines.count + 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? self.tr("Трек и тайминги", "Track and timing") : self.tr("Подарки по строкам", "Gifts by lyric")
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        return self.tr("У каждой строки свой подарок. Например: ring, heart или LowRider-777. Строки без подарка пропускаются.", "Choose one gift per line, such as ring, heart or LowRider-777. Lines without a gift are skipped.")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 {
            switch indexPath.row {
            case 6:
                cell.textLabel?.text = self.tr("Фрагмент трека", "Track range")
                cell.detailTextLabel?.text = self.audio == nil ? nil : String(format: "%.2f – %.2f s", self.clip.lowerBound, self.clip.upperBound)
                cell.isUserInteractionEnabled = self.audio != nil
            case 0:
                cell.textLabel?.text = self.tr("Выбрать аудио", "Choose audio")
                cell.detailTextLabel?.text = self.audio?.lastPathComponent
            case 1:
                cell.textLabel?.text = self.tr("Распознать слова и бит", "Recognize lyrics and beats")
                cell.detailTextLabel?.text = self.busy ? self.tr("Обработка…", "Processing…") : self.tr("На устройстве", "On device")
            case 2:
                cell.textLabel?.text = self.tr("Язык трека", "Track language")
                cell.detailTextLabel?.text = self.locale.localizedString(forIdentifier: self.locale.identifier)
            case 3:
                cell.textLabel?.text = self.tr("Пауза между строками", "Pause between lyrics")
                cell.detailTextLabel?.text = String(format: "%.2f s", self.pause)
            case 4:
                cell.textLabel?.text = self.tr("Подогнать под бит", "Snap to beat")
                cell.detailTextLabel?.text = self.snap ? self.tr("Вкл.", "On") : self.tr("Выкл.", "Off")
            default:
                cell.textLabel?.text = self.tr("Пак премиум-эмодзи", "Premium emoji pack")
                cell.detailTextLabel?.text = self.pack ?? "t.me/addemoji/…"
            }
        } else if indexPath.row < self.lines.count {
            let line = self.lines[indexPath.row]
            cell.textLabel?.text = line.text
            cell.detailTextLabel?.text = String(format: "%.2f s", line.time) + "  ·  " + (line.gift.isEmpty ? self.tr("Без подарка", "No gift") : line.gift)
        } else {
            cell.textLabel?.text = self.tr("Добавить строку", "Add lyric")
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !self.busy else { return }
        if indexPath.section == 1 {
            self.editLine(indexPath.row)
            return
        }
        switch indexPath.row {
        case 6:
            guard self.audio != nil else { return }
            self.edit(self.tr("Начало и конец в секундах", "Start and end in seconds"), values: [
                (String(self.clip.lowerBound), self.tr("Начало", "Start"), .decimalPad),
                (String(self.clip.upperBound), self.tr("Конец", "End"), .decimalPad)
            ]) { [weak self] values in
                guard let self else { return }
                guard let start = self.seconds(values[0]), let end = self.seconds(values[1]),
                      start >= 0, start < end, end <= self.duration else {
                    self.alert(self.tr("Укажи начало и конец в пределах трека.", "Choose a start before the end within the track duration."))
                    return
                }
                self.clip = start ..< end
                self.refresh()
            }
        case 0:
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: false)
            picker.delegate = self
            self.present(picker, animated: true)
        case 1:
            self.analyze()
        case 2:
            let alert = UIAlertController(title: self.tr("Язык трека", "Track language"), message: nil, preferredStyle: .alert)
            for locale in [Locale(identifier: "ru-RU"), Locale(identifier: "en-US"), Locale.current] {
                alert.addAction(UIAlertAction(title: locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier, style: .default) { [weak self] _ in
                    self?.locale = locale
                    self?.refresh()
                })
            }
            alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
            self.present(alert, animated: true)
        case 3:
            self.edit(self.tr("Пауза в секундах", "Pause in seconds"), values: [(String(self.pause), "0.45", .decimalPad)]) { [weak self] values in
                guard let self, let value = self.seconds(values[0]), (0.05 ... 4.0).contains(value) else { return }
                self.pause = value
                self.applyTiming()
                self.refresh()
            }
        case 4:
            self.snap.toggle()
            if self.snap {
                for index in self.lines.indices {
                    let start = self.lines[index].time
                    if let beat = self.beats.min(by: { abs($0 - start) < abs($1 - start) }), abs(beat - start) <= 0.22 {
                        self.lines[index].time = beat
                    }
                }
                self.lines.sort { $0.time < $1.time }
            }
            self.refresh()
        default:
            self.edit(self.tr("Пак эмодзи", "Emoji pack"), values: [(self.pack ?? "", "t.me/addemoji/…", .URL)]) { [weak self] values in
                let value = values[0].trimmingCharacters(in: .whitespacesAndNewlines)
                self?.pack = value.isEmpty ? nil : value
                self?.refresh()
            }
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return !self.busy && indexPath.section == 1 && indexPath.row < self.lines.count
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, self.lines.indices.contains(indexPath.row) else { return }
        self.lines.remove(at: indexPath.row)
        self.refresh()
    }

    private func seconds(_ text: String) -> Double? {
        return Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
    }

    private func editLine(_ index: Int) {
        let line = self.lines.indices.contains(index) ? self.lines[index] : .init(time: self.clip.lowerBound, text: "")
        self.edit(self.tr("Строка, подарок и время", "Lyric, gift and cue time"), values: [
            (line.text, self.tr("Подпись подарка", "Gift caption"), .default),
            (line.gift, "heart / LowRider-777", .default),
            (String(format: "%.2f", line.time), self.tr("Секунды", "Seconds"), .decimalPad)
        ]) { [weak self] values in
            guard let self, let time = self.seconds(values[2]), time >= 0,
                  self.duration == 0 || time < self.duration else {
                self?.alert(self?.tr("Проверь время строки.", "Check the cue time.") ?? "")
                return
            }
            let line = CreatorAudioLine(time: time, text: values[0], gift: values[1].trimmingCharacters(in: .whitespacesAndNewlines))
            if self.lines.indices.contains(index) {
                self.lines[index] = line
            } else {
                self.lines.append(line)
            }
            self.lines.sort { $0.time < $1.time }
            self.refresh()
        }
    }

    private func edit(_ title: String, values: [(String, String, UIKeyboardType)], apply: @escaping ([String]) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        for (value, hint, keyboard) in values {
            alert.addTextField { field in
                field.text = value
                field.placeholder = hint
                field.keyboardType = keyboard
                field.autocapitalizationType = .none
            }
        }
        alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: self.tr("Сохранить", "Save"), style: .default) { [weak alert] _ in
            guard let fields = alert?.textFields else { return }
            apply(fields.map { $0.text ?? "" })
        })
        self.present(alert, animated: true)
    }

    private func alert(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let source = urls.first else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("creator-audio-\(UUID().uuidString)", isDirectory: true)
        let target = directory.appendingPathComponent(source.lastPathComponent)
        self.busy = true
        self.refresh()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                let coordinator = NSFileCoordinator()
                var coordinationError: NSError?
                var copyError: Error?
                coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
                    do { try FileManager.default.copyItem(at: url, to: target) } catch { copyError = error }
                }
                if let coordinationError { throw coordinationError }
                if let copyError { throw copyError }
                let file = try AVAudioFile(forReading: target)
                let duration = Double(file.length) / file.processingFormat.sampleRate
                guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let beats = try CreatorAudioAnalysis.beats(audio: target)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { try? FileManager.default.removeItem(at: directory); return }
                    if let previous = self.directory { try? FileManager.default.removeItem(at: previous) }
                    self.directory = directory
                    self.audio = target
                    self.duration = duration
                    self.clip = 0 ..< duration
                    self.beats = beats
                    self.words = []
                    self.lines = []
                    self.busy = false
                    self.refresh()
                    self.analyze()
                }
            } catch {
                try? FileManager.default.removeItem(at: directory)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.busy = false
                    self.refresh()
                    self.alert(self.tr("Не удалось открыть этот аудиофайл.", "Could not open this audio file."))
                }
            }
        }
    }

    private func analyze() {
        guard let audio = self.audio, !self.busy else { return }
        self.busy = true
        self.refresh()
        let token = UUID()
        self.requestToken = token
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestToken == token else { return }
                guard status == .authorized, let recognizer = SFSpeechRecognizer(locale: self.locale),
                      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                    self.finishAnalysis(nil, token: token)
                    return
                }
                self.recognizer = recognizer
                let request = SFSpeechURLRecognitionRequest(url: audio)
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = false
                request.taskHint = .dictation
                self.task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    guard result?.isFinal == true || error != nil else { return }
                    let words = result?.bestTranscription.segments.map {
                        CreatorAudioWord(text: $0.substring, start: $0.timestamp, end: $0.timestamp + $0.duration)
                    }
                    DispatchQueue.main.async { [weak self] in self?.finishAnalysis(words, token: token) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 120.0) { [weak self] in
                    guard self?.requestToken == token else { return }
                    self?.task?.cancel()
                    self?.finishAnalysis(nil, token: token)
                }
            }
        }
    }

    private func finishAnalysis(_ words: [CreatorAudioWord]?, token: UUID) {
        guard self.requestToken == token else { return }
        self.requestToken = UUID()
        self.task = nil
        self.recognizer = nil
        self.busy = false
        if let words, !words.isEmpty {
            self.words = words
            self.applyTiming()
            self.refresh()
        } else {
            self.refresh()
            self.alert(self.tr("Распознавание на устройстве недоступно или слова не найдены. Строки и время можно добавить вручную.", "On-device recognition is unavailable or found no lyrics. You can enter lyrics and times manually."))
        }
    }

    private func applyTiming() {
        guard !self.words.isEmpty else { return }
        let previous = self.lines
        var used: Set<Int> = []
        self.lines = CreatorAudioAnalysis.lines(words: self.words, beats: self.beats, pause: self.pause, snap: self.snap).map { lyric in
            var lyric = lyric
            if let index = previous.indices.first(where: { !used.contains($0) && abs(previous[$0].time - lyric.time) < 0.25 }) {
                lyric.gift = previous[index].gift
                used.insert(index)
            }
            return lyric
        }
    }

    @objc private func play() {
        guard let audio = self.audio, let directory = self.directory, !self.busy else { return }
        let settings = CreatorModeManager.shared.loadSettings(accountId: self.accountId)
        guard settings.isActive, !settings.usesGroupTarget, let target = settings.targetChatPeerId else {
            self.alert(self.tr("Выбери чат и профиль в Creator Mode.", "Choose a chat and an appearance profile in Creator Mode."))
            return
        }
        let cues = self.selectedCues
        guard !cues.isEmpty else { return }
        let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(target))
        self.busy = true
        self.refresh()
        self.prepare.set((CreatorAudioPlayback.prepare(context: self.context, peerId: peerId, cues: cues, pack: self.pack)
        |> deliverOnMainQueue).start(next: { [weak self] plan in
            guard let self else { return }
            self.busy = false
            self.refresh()
            guard let plan else {
                self.alert(self.tr("Проверь названия подарков и ссылку на премиум-пак.", "Check the gift names and premium emoji pack link."))
                return
            }
            do {
                let session = try CreatorAudioPlayback(context: self.context, peer: plan.peer, url: audio, directory: directory, clip: self.clip, cues: plan.cues, emoji: plan.emoji)
                self.directory = nil
                let openChat = self.openChat
                self.dismiss(animated: true) {
                    openChat(plan.peer)
                    session.start()
                }
            } catch {
                self.alert(self.tr("Не удалось начать воспроизведение.", "Could not start playback."))
            }
        }))
    }
}
