//
//  MailStorage.swift
//  Aftershock
//
//  Manages FidoNet spool directories (inbound, outbound, bad, files) and persistent
//  area/message storage with MSGID deduplication and per-area retention limits.
//

import Foundation

public struct StoredMessage: Codable, Equatable {
    public let id: String
    public let areaTag: String
    public let fromName: String
    public let toName: String
    public let fromAddress: String
    public let toAddress: String
    public let subject: String
    public let date: Date
    public let dateString: String
    public let body: String
    public let kludges: [String]
    public let msgId: String?
    public let replyId: String?
    public var isRead: Bool
    public var isOutbound: Bool
    public var isSent: Bool
    public let attributesRaw: UInt16

    public init(
        id: String = UUID().uuidString,
        areaTag: String,
        fromName: String,
        toName: String,
        fromAddress: String,
        toAddress: String,
        subject: String,
        date: Date,
        dateString: String,
        body: String,
        kludges: [String],
        msgId: String?,
        replyId: String?,
        isRead: Bool = false,
        isOutbound: Bool = false,
        isSent: Bool = false,
        attributesRaw: UInt16 = 0
    ) {
        self.id = id
        self.areaTag = areaTag
        self.fromName = fromName
        self.toName = toName
        self.fromAddress = fromAddress
        self.toAddress = toAddress
        self.subject = subject
        self.date = date
        self.dateString = dateString
        self.body = body
        self.kludges = kludges
        self.msgId = msgId
        self.replyId = replyId
        self.isRead = isRead
        self.isOutbound = isOutbound
        self.isSent = isSent
        self.attributesRaw = attributesRaw
    }

    public var dedupKey: String {
        if let mid = msgId, !mid.isEmpty {
            return "msgid:\(mid.lowercased())"
        }
        return "hash:\(areaTag.uppercased())|\(fromAddress)|\(fromName)|\(toName)|\(dateString)|\(subject)"
    }
}

public struct MessageArea: Codable, Equatable {
    public let tag: String
    public var totalCount: Int
    public var unreadCount: Int
    public var lastMessageDate: Date?
    public var areaDescription: String

    public var isNetmail: Bool {
        return tag.uppercased() == MailStorage.netmailTag
    }

    public var isSentNetmail: Bool {
        return tag.uppercased() == MailStorage.sentNetmailTag
    }

    public var isNetmailFolder: Bool {
        return isNetmail || isSentNetmail
    }

    public init(
        tag: String,
        totalCount: Int = 0,
        unreadCount: Int = 0,
        lastMessageDate: Date? = nil,
        areaDescription: String = ""
    ) {
        self.tag = tag.uppercased()
        self.totalCount = totalCount
        self.unreadCount = unreadCount
        self.lastMessageDate = lastMessageDate
        self.areaDescription = areaDescription
    }

    private enum CodingKeys: String, CodingKey {
        case tag
        case totalCount
        case unreadCount
        case lastMessageDate
        case areaDescription
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tag = try container.decode(String.self, forKey: .tag).uppercased()
        self.totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        self.unreadCount = try container.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
        self.lastMessageDate = try container.decodeIfPresent(Date.self, forKey: .lastMessageDate)
        self.areaDescription = try container.decodeIfPresent(String.self, forKey: .areaDescription) ?? ""
    }
}

public class MailStorage {

    public static let shared = MailStorage()
    public static let didUpdateNotification = Notification.Name("AftershockMailStorageDidUpdate")
    public static let netmailTag = "NETMAIL"
    public static let sentNetmailTag = "SENT_NETMAIL"

    public let rootDirectory: URL
    public let inboundDirectory: URL
    public let outboundDirectory: URL
    public let badDirectory: URL
    public let filesDirectory: URL
    public let msgbaseDirectory: URL

    private let accessQueue = DispatchQueue(label: "com.asvcorp.Aftershock.MailStorage")
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(rootDirectory: URL? = nil) {
        if let customRoot = rootDirectory {
            self.rootDirectory = customRoot
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.rootDirectory = appSupport.appendingPathComponent("Aftershock", isDirectory: true)
        }

        self.inboundDirectory = self.rootDirectory.appendingPathComponent("inbound", isDirectory: true)
        self.outboundDirectory = self.rootDirectory.appendingPathComponent("outbound", isDirectory: true)
        self.badDirectory = self.rootDirectory.appendingPathComponent("bad", isDirectory: true)
        self.filesDirectory = self.rootDirectory.appendingPathComponent("files", isDirectory: true)
        self.msgbaseDirectory = self.rootDirectory.appendingPathComponent("msgbase", isDirectory: true)

        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        createDirectoriesIfNeeded()
        ensureNetmailAreasExistAndMigrate()
    }

    private func createDirectoriesIfNeeded() {
        let dirs = [rootDirectory, inboundDirectory, outboundDirectory, badDirectory, filesDirectory, msgbaseDirectory]
        for dir in dirs {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
    }

    private func ensureNetmailAreasExistAndMigrate() {
        accessQueue.sync {
            var areas = loadAreasLocked()
            var areasModified = false

            if !areas.contains(where: { $0.tag == MailStorage.netmailTag }) {
                areas.insert(MessageArea(tag: MailStorage.netmailTag), at: 0)
                areasModified = true
            }
            if !areas.contains(where: { $0.tag == MailStorage.sentNetmailTag }) {
                areas.append(MessageArea(tag: MailStorage.sentNetmailTag))
                areasModified = true
            }

            // Migrate any previously stored outbound Netmail messages into the dedicated SENT_NETMAIL folder.
            let netmailMessages = loadMessagesLocked(forArea: MailStorage.netmailTag)
            let outboundInNetmail = netmailMessages.filter { $0.isOutbound }
            if !outboundInNetmail.isEmpty {
                let remainingInbound = netmailMessages.filter { !$0.isOutbound }
                var sentMessages = loadMessagesLocked(forArea: MailStorage.sentNetmailTag)
                var seenKeys = Set(sentMessages.map { $0.dedupKey })

                for msg in outboundInNetmail {
                    let migrated = StoredMessage(
                        id: msg.id,
                        areaTag: MailStorage.sentNetmailTag,
                        fromName: msg.fromName,
                        toName: msg.toName,
                        fromAddress: msg.fromAddress,
                        toAddress: msg.toAddress,
                        subject: msg.subject,
                        date: msg.date,
                        dateString: msg.dateString,
                        body: msg.body,
                        kludges: msg.kludges,
                        msgId: msg.msgId,
                        replyId: msg.replyId,
                        isRead: true,
                        isOutbound: true,
                        isSent: msg.isSent,
                        attributesRaw: msg.attributesRaw
                    )
                    let key = migrated.dedupKey
                    if !seenKeys.contains(key) {
                        seenKeys.insert(key)
                        sentMessages.append(migrated)
                    }
                }
                sentMessages.sort { $0.date < $1.date }

                saveMessagesLocked(remainingInbound, forArea: MailStorage.netmailTag)
                saveMessagesLocked(sentMessages, forArea: MailStorage.sentNetmailTag)
                updateAreaMetadata(&areas, tag: MailStorage.netmailTag, messages: remainingInbound)
                updateAreaMetadata(&areas, tag: MailStorage.sentNetmailTag, messages: sentMessages)
                areasModified = true
            }

            if areasModified {
                saveAreasLocked(areas)
            }
        }
    }

    // MARK: - Spool Directories (Inbound / Outbound / Bad / Files)

    public func listInboundFiles() -> [URL] {
        return listRegularFiles(in: inboundDirectory)
    }

    public func listOutboundFiles() -> [URL] {
        return listRegularFiles(in: outboundDirectory)
    }

    public func outboundCount() -> Int {
        return listOutboundFiles().count
    }

    public func inboundCount() -> Int {
        return listInboundFiles().count
    }

    private func listRegularFiles(in directory: URL) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items.filter { url in
            let isRegular = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            return isRegular && !url.lastPathComponent.hasSuffix(".tmp")
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Writes an outbound packet file atomically into the outbound spool directory.
    @discardableResult
    public func writeOutboundFile(data: Data, filename: String) throws -> URL {
        createDirectoriesIfNeeded()
        let safeName = (filename as NSString).lastPathComponent
        let destURL = outboundDirectory.appendingPathComponent(safeName)
        try data.write(to: destURL, options: .atomic)
        postUpdateNotification()
        return destURL
    }

    /// Writes an inbound file atomically into the inbound spool directory (avoiding collisions).
    @discardableResult
    public func saveInboundFile(data: Data, filename: String) throws -> URL {
        createDirectoriesIfNeeded()
        let safeName = sanitizeFilename(filename)
        let destURL = uniqueFileURL(in: inboundDirectory, preferredName: safeName)
        try data.write(to: destURL, options: .atomic)
        postUpdateNotification()
        return destURL
    }

    /// Moves a temporary received file into the inbound directory.
    @discardableResult
    public func moveIntoInbound(from tempURL: URL, filename: String) throws -> URL {
        createDirectoriesIfNeeded()
        let safeName = sanitizeFilename(filename)
        let destURL = uniqueFileURL(in: inboundDirectory, preferredName: safeName)
        try fileManager.moveItem(at: tempURL, to: destURL)
        postUpdateNotification()
        return destURL
    }

    public func removeOutboundFile(at url: URL) {
        try? fileManager.removeItem(at: url)
        postUpdateNotification()
    }

    public func moveToBad(from url: URL) {
        createDirectoriesIfNeeded()
        let dest = uniqueFileURL(in: badDirectory, preferredName: url.lastPathComponent)
        do {
            try fileManager.moveItem(at: url, to: dest)
        } catch {
            try? fileManager.removeItem(at: url)
        }
    }

    public func moveToFiles(from url: URL) {
        createDirectoriesIfNeeded()
        let dest = uniqueFileURL(in: filesDirectory, preferredName: url.lastPathComponent)
        do {
            try fileManager.moveItem(at: url, to: dest)
        } catch {
            try? fileManager.removeItem(at: url)
        }
    }

    public func temporaryInboundURL(for filename: String) -> URL {
        createDirectoriesIfNeeded()
        let safe = sanitizeFilename(filename)
        return inboundDirectory.appendingPathComponent("\(safe).\(UUID().uuidString.prefix(8)).tmp")
    }

    private func sanitizeFilename(_ name: String) -> String {
        let base = (name as NSString).lastPathComponent
        let cleaned = base.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "unnamed.pkt" : cleaned
    }

    private func uniqueFileURL(in directory: URL, preferredName: String) -> URL {
        var candidate = directory.appendingPathComponent(preferredName)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var counter = 1
        while fileManager.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(stem)_\(counter)" : "\(stem)_\(counter).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }

    // MARK: - Areas & Messages

    public func getAreas() -> [MessageArea] {
        return accessQueue.sync {
            let areas = loadAreasLocked()
            return sortAreas(areas)
        }
    }

    @discardableResult
    public func ensureAreaExists(tag: String, description: String = "") -> MessageArea {
        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let finalTag = normalized.isEmpty ? MailStorage.netmailTag : normalized
        let trimmedDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let area: MessageArea = accessQueue.sync {
            var areas = loadAreasLocked()
            if let idx = areas.firstIndex(where: { $0.tag == finalTag }) {
                if !trimmedDesc.isEmpty && areas[idx].areaDescription != trimmedDesc {
                    areas[idx].areaDescription = trimmedDesc
                    saveAreasLocked(areas)
                }
                return areas[idx]
            }
            let created = MessageArea(tag: finalTag, areaDescription: trimmedDesc)
            areas.append(created)
            saveAreasLocked(areas)
            return created
        }
        postUpdateNotification()
        return area
    }

    public func updateAreaDescription(tag: String, description: String) {
        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let trimmedDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        accessQueue.sync {
            var areas = loadAreasLocked()
            if let idx = areas.firstIndex(where: { $0.tag == normalized }) {
                areas[idx].areaDescription = trimmedDesc
                saveAreasLocked(areas)
            }
        }
        postUpdateNotification()
    }

    public func totalUnreadCounts() -> (netmail: Int, echoes: Int) {
        return accessQueue.sync {
            let areas = loadAreasLocked()
            var netmailUnread = 0
            var echoesUnread = 0
            for area in areas {
                if area.isNetmail {
                    netmailUnread += area.unreadCount
                } else if !area.isSentNetmail {
                    echoesUnread += area.unreadCount
                }
            }
            return (netmailUnread, echoesUnread)
        }
    }

    public func getMessages(inArea tag: String) -> [StoredMessage] {
        let normalized = tag.uppercased()
        return accessQueue.sync {
            return loadMessagesLocked(forArea: normalized)
        }
    }

    /// Inserts messages into an area with deduplication and max-messages pruning.
    /// Returns the number of newly inserted (non-duplicate) messages.
    @discardableResult
    public func addMessages(_ newMessages: [StoredMessage], maxMessagesPerArea: Int = SettingsHelper.DEFAULT_MAX_MESSAGES) -> Int {
        guard !newMessages.isEmpty else { return 0 }

        var insertedTotal = 0
        accessQueue.sync {
            var areas = loadAreasLocked()
            let grouped = Dictionary(grouping: newMessages, by: { $0.areaTag.uppercased() })

            for (areaTag, incoming) in grouped {
                var existing = loadMessagesLocked(forArea: areaTag)
                var seenKeys = Set(existing.map { $0.dedupKey })

                var addedInArea = 0
                for msg in incoming {
                    let key = msg.dedupKey
                    if !seenKeys.contains(key) {
                        seenKeys.insert(key)
                        existing.append(msg)
                        addedInArea += 1
                    }
                }

                if addedInArea > 0 {
                    existing.sort { $0.date < $1.date }
                    if maxMessagesPerArea > 0 && existing.count > maxMessagesPerArea {
                        existing = Array(existing.suffix(maxMessagesPerArea))
                    }
                    saveMessagesLocked(existing, forArea: areaTag)
                    insertedTotal += addedInArea
                }

                updateAreaMetadata(&areas, tag: areaTag, messages: existing)
            }

            saveAreasLocked(areas)
        }

        if insertedTotal > 0 {
            postUpdateNotification()
        }
        return insertedTotal
    }

    public func markMessageRead(id: String, inArea tag: String) {
        let normalized = tag.uppercased()
        var changed = false
        accessQueue.sync {
            var messages = loadMessagesLocked(forArea: normalized)
            if let idx = messages.firstIndex(where: { $0.id == id }), !messages[idx].isRead {
                messages[idx].isRead = true
                saveMessagesLocked(messages, forArea: normalized)
                var areas = loadAreasLocked()
                updateAreaMetadata(&areas, tag: normalized, messages: messages)
                saveAreasLocked(areas)
                changed = true
            }
        }
        if changed {
            postUpdateNotification()
        }
    }

    public func markAllRead(inArea tag: String) {
        let normalized = tag.uppercased()
        accessQueue.sync {
            var messages = loadMessagesLocked(forArea: normalized)
            for idx in messages.indices {
                messages[idx].isRead = true
            }
            saveMessagesLocked(messages, forArea: normalized)
            var areas = loadAreasLocked()
            updateAreaMetadata(&areas, tag: normalized, messages: messages)
            saveAreasLocked(areas)
        }
        postUpdateNotification()
    }

    public func markOutboundMessagesSent() {
        accessQueue.sync {
            let areas = loadAreasLocked()
            for area in areas {
                var messages = loadMessagesLocked(forArea: area.tag)
                var modified = false
                for idx in messages.indices where messages[idx].isOutbound && !messages[idx].isSent {
                    messages[idx].isSent = true
                    modified = true
                }
                if modified {
                    saveMessagesLocked(messages, forArea: area.tag)
                }
            }
        }
        postUpdateNotification()
    }

    public func deleteMessage(id: String, inArea tag: String) {
        let normalized = tag.uppercased()
        accessQueue.sync {
            var messages = loadMessagesLocked(forArea: normalized)
            messages.removeAll { $0.id == id }
            saveMessagesLocked(messages, forArea: normalized)
            var areas = loadAreasLocked()
            updateAreaMetadata(&areas, tag: normalized, messages: messages)
            saveAreasLocked(areas)
        }
        postUpdateNotification()
    }

    public func deleteArea(tag: String) {
        let normalized = tag.uppercased()
        guard normalized != MailStorage.netmailTag && normalized != MailStorage.sentNetmailTag else { return }
        accessQueue.sync {
            var areas = loadAreasLocked()
            areas.removeAll { $0.tag == normalized }
            saveAreasLocked(areas)
            try? fileManager.removeItem(at: messagesFileURL(forArea: normalized))
        }
        postUpdateNotification()
    }

    // MARK: - Persistence Helpers

    private var areasFileURL: URL {
        return msgbaseDirectory.appendingPathComponent("areas.json")
    }

    private func messagesFileURL(forArea tag: String) -> URL {
        let hash = FidoCrypto.encodeHex(FidoCrypto.md5(Data(tag.uppercased().utf8)))
        return msgbaseDirectory.appendingPathComponent("area_\(hash).json")
    }

    private func loadAreasLocked() -> [MessageArea] {
        guard let data = try? Data(contentsOf: areasFileURL),
              let areas = try? decoder.decode([MessageArea].self, from: data) else {
            return [
                MessageArea(tag: MailStorage.netmailTag),
                MessageArea(tag: MailStorage.sentNetmailTag)
            ]
        }
        return areas
    }

    private func saveAreasLocked(_ areas: [MessageArea]) {
        if let data = try? encoder.encode(sortAreas(areas)) {
            try? data.write(to: areasFileURL, options: .atomic)
        }
    }

    private func loadMessagesLocked(forArea tag: String) -> [StoredMessage] {
        let url = messagesFileURL(forArea: tag)
        guard let data = try? Data(contentsOf: url),
              let messages = try? decoder.decode([StoredMessage].self, from: data) else {
            return []
        }
        return messages
    }

    private func saveMessagesLocked(_ messages: [StoredMessage], forArea tag: String) {
        let url = messagesFileURL(forArea: tag)
        if let data = try? encoder.encode(messages) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func updateAreaMetadata(_ areas: inout [MessageArea], tag: String, messages: [StoredMessage]) {
        let unread = messages.filter { !$0.isRead }.count
        let lastDate = messages.last?.date
        if let idx = areas.firstIndex(where: { $0.tag == tag }) {
            areas[idx].totalCount = messages.count
            areas[idx].unreadCount = unread
            areas[idx].lastMessageDate = lastDate
        } else {
            areas.append(MessageArea(tag: tag, totalCount: messages.count, unreadCount: unread, lastMessageDate: lastDate))
        }
    }

    private func sortAreas(_ areas: [MessageArea]) -> [MessageArea] {
        return areas.sorted { lhs, rhs in
            if lhs.isNetmail != rhs.isNetmail {
                return lhs.isNetmail
            }
            if lhs.isSentNetmail != rhs.isSentNetmail {
                return lhs.isSentNetmail
            }
            return lhs.tag < rhs.tag
        }
    }

    private func postUpdateNotification() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: MailStorage.didUpdateNotification, object: nil)
        }
    }
}
