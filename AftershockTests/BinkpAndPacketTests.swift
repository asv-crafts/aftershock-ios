//
//  BinkpAndPacketTests.swift
//  AftershockTests
//
//  Unit tests for Binkp protocol client, CRAM-MD5/CRC-32 crypto, FidoNet Type 2+ .PKT
//  parsing/serialization, ZIP ARCmail bundle extraction, PacketProcessor, and SettingsHelper.
//

import XCTest
@testable import Aftershock

private final class MockBinkpTransport: BinkpTransport {
    var writtenFrames: [BinkpFrame] = []
    private var incomingQueue: [BinkpFrame] = []
    private var onWrite: ((BinkpFrame, MockBinkpTransport) -> Void)?
    var connectedHost: String?
    var connectedPort: Int?
    var isClosed = false

    init(initialIncoming: [BinkpFrame] = [], onWrite: ((BinkpFrame, MockBinkpTransport) -> Void)? = nil) {
        self.incomingQueue = initialIncoming
        self.onWrite = onWrite
    }

    func enqueueIncoming(_ frames: [BinkpFrame]) {
        incomingQueue.append(contentsOf: frames)
    }

    func connect(host: String, port: Int, timeout: TimeInterval) throws {
        connectedHost = host
        connectedPort = port
    }

    func writeFrame(_ frame: BinkpFrame, timeout: TimeInterval) throws {
        writtenFrames.append(frame)
        onWrite?(frame, self)
    }

    func readFrame(timeout: TimeInterval) throws -> BinkpFrame {
        guard !incomingQueue.isEmpty else {
            throw BinkpTransportError.connectionClosed
        }
        return incomingQueue.removeFirst()
    }

    func hasReadableData(timeoutMs: Int32) throws -> Bool {
        return !incomingQueue.isEmpty
    }

    func close() {
        isClosed = true
    }

    func cancel() {
        isClosed = true
    }
}

class BinkpAndPacketTests: XCTestCase {

    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AftershockTests_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true, attributes: nil)
    }

    override func tearDown() {
        if let root = tempRoot {
            try? FileManager.default.removeItem(at: root)
        }
        super.tearDown()
    }

    // MARK: - Crypto & CRAM-MD5 Tests

    func testMD5TestVectors() {
        XCTAssertEqual(FidoCrypto.encodeHex(FidoCrypto.md5(Data())), "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertEqual(FidoCrypto.encodeHex(FidoCrypto.md5(Data("abc".utf8))), "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(FidoCrypto.encodeHex(FidoCrypto.md5(Data("message digest".utf8))), "f96b697d7cb7938d525a2f31aaf161d0")
    }

    func testHMACMD5AndBinkpCramMD5() {
        // RFC 2104 / RFC 2202 test vector #2: key = "Jefe", data = "what do ya want for nothing?"
        let key = Data("Jefe".utf8)
        let msg = Data("what do ya want for nothing?".utf8)
        let digest = FidoCrypto.encodeHex(FidoCrypto.hmacMD5(key: key, message: msg))
        XCTAssertEqual(digest, "750c783e6ab0b503eaa86e310a5db738")

        let challengeHex = FidoCrypto.encodeHex(msg)
        let cram = FidoCrypto.binkpCramMD5Response(challengeHex: challengeHex, password: "Jefe")
        XCTAssertEqual(cram, "CRAM-MD5-750c783e6ab0b503eaa86e310a5db738")
    }

    func testCRC32TestVector() {
        let crc = FidoCrypto.crc32(Data("123456789".utf8))
        XCTAssertEqual(crc, 0xCBF43926)
    }

    // MARK: - Codepage Tests

    func testCP866AndRussianNReplacement() {
        let text = "Привет, НОВЫЙ мир!"
        let encodedExact = FidoCodepage.cp866.encode(text, replaceRussianN: false)
        XCTAssertEqual(FidoCodepage.cp866.decode(encodedExact), text)

        let encodedSafe = FidoCodepage.cp866.encode(text, replaceRussianN: true)
        XCTAssertFalse(encodedSafe.contains(0x8D), "Soft-CR byte 0x8D must be replaced with Latin H when replaceRussianN is true")
        XCTAssertEqual(FidoCodepage.cp866.decode(encodedSafe), "Привет, HОВЫЙ мир!")
    }

    func testCHRSKludgeParsing() {
        XCTAssertEqual(FidoCodepage.fromCHRS("CP866 2"), .cp866)
        XCTAssertEqual(FidoCodepage.fromCHRS("IBMPC 2"), .cp866)
        XCTAssertEqual(FidoCodepage.fromCHRS("CP437 2"), .cp437)
        XCTAssertEqual(FidoCodepage.fromCHRS("UTF-8 4"), .utf8)
        XCTAssertEqual(FidoCodepage.fromCHRS("LATIN-1 2"), .latin1)
    }

    // MARK: - FidoPacket Type 2+ Round-Trip Tests

    func testType2PlusPacketSerializeAndParseRoundTrip() throws {
        let orig = try FTNAddress(address: "2:292/854.1@fidonet")
        let boss = try FTNAddress(address: "2:292/854@fidonet")
        let dest = try FTNAddress(address: "2:5020/1042.42@fidonet")

        let netmail = FidoPackedMessage(
            origAddress: orig,
            destAddress: dest,
            attributes: [.private, .local],
            toName: "Sysop",
            fromName: "Rudi Timmermans",
            subject: "Hello Netmail",
            areaTag: nil,
            body: "Testing FTS-0001 Netmail routing.",
            kludges: ["MSGID: 2:292/854.1 12345678", "PID: AfterShock/iOS 1.0"],
            msgId: "2:292/854.1 12345678",
            charset: .cp437,
            tearline: "--- AfterShock/iOS"
        )

        let echomail = FidoPackedMessage(
            origAddress: orig,
            destAddress: boss,
            attributes: [.local],
            toName: "All",
            fromName: "Rudi Timmermans",
            subject: "Echo Test",
            areaTag: "FIDOTEST",
            body: "Hello from iOS!",
            kludges: ["MSGID: 2:292/854.1 12345679"],
            msgId: "2:292/854.1 12345679",
            charset: .utf8,
            originLine: " * Origin: AfterShock Point (2:292/854.1)",
            tearline: "--- AfterShock/iOS"
        )

        let header = FidoPacketHeader(origAddress: orig, destAddress: boss, password: "SECRETPW")
        let packet = FidoPacket(header: header, messages: [netmail, echomail])
        let raw = packet.serialize(codepage: .cp437)

        let parsed = try FidoPacket.parse(data: raw, defaultCodepage: .cp437)
        XCTAssertTrue(parsed.header.isType2Plus)
        XCTAssertEqual(parsed.header.origAddress.string4D, "2:292/854.1")
        XCTAssertEqual(parsed.header.destAddress.string4D, "2:292/854")
        XCTAssertEqual(parsed.header.password, "SECRETPW")
        XCTAssertEqual(parsed.messages.count, 2)

        let parsedNet = parsed.messages[0]
        XCTAssertTrue(parsedNet.isNetmail)
        XCTAssertEqual(parsedNet.origAddress.string4D, "2:292/854.1")
        XCTAssertEqual(parsedNet.destAddress.string4D, "2:5020/1042.42")
        XCTAssertEqual(parsedNet.subject, "Hello Netmail")
        XCTAssertTrue(parsedNet.body.contains("Testing FTS-0001 Netmail routing."))

        let parsedEcho = parsed.messages[1]
        XCTAssertFalse(parsedEcho.isNetmail)
        XCTAssertEqual(parsedEcho.normalizedAreaTag, "FIDOTEST")
        XCTAssertEqual(parsedEcho.msgId, "2:292/854.1 12345679")
        XCTAssertTrue(parsedEcho.body.contains("Hello from iOS!"))
    }

    // MARK: - ZIP Bundle & PacketProcessor Tests

    func testZipBundleTossingAndDeduplication() throws {
        let storage = MailStorage(rootDirectory: tempRoot)
        let processor = PacketProcessor(storage: storage, logger: { _ in })

        let orig = try FTNAddress(address: "2:292/854")
        let dest = try FTNAddress(address: "2:292/854.1")
        let msg = FidoPackedMessage(
            origAddress: orig,
            destAddress: dest,
            toName: "All",
            fromName: "Boss Sysop",
            subject: "Welcome to FidoNet",
            areaTag: "BENELUX.SYSOP",
            body: "Welcome aboard!",
            msgId: "2:292/854 aabbccdd",
            charset: .cp437
        )
        let pktData = FidoPacket(header: FidoPacketHeader(origAddress: orig, destAddress: dest), messages: [msg]).serialize()
        let zipData = ZipBundleExtractor.createStoredZip(entries: [ZipBundleEntry(filename: "aabbccdd.pkt", data: pktData)])

        XCTAssertTrue(ZipBundleExtractor.isZipData(zipData))
        XCTAssertTrue(ZipBundleExtractor.isBundleFilename("0000fffe.mo0"))

        _ = try storage.saveInboundFile(data: zipData, filename: "0000fffe.mo0")
        let firstRun = processor.processInboundDirectory(settings: nil)
        XCTAssertEqual(firstRun.bundlesUnpacked, 1)
        XCTAssertEqual(firstRun.packetsProcessed, 1)
        XCTAssertEqual(firstRun.messagesTossed, 1)
        XCTAssertEqual(firstRun.duplicatesSkipped, 0)

        let messages = storage.getMessages(inArea: "BENELUX.SYSOP")
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages.first?.subject, "Welcome to FidoNet")

        // Toss the exact same bundle again: should be skipped as duplicate via MSGID
        _ = try storage.saveInboundFile(data: zipData, filename: "0000fffe.mo1")
        let secondRun = processor.processInboundDirectory(settings: nil)
        XCTAssertEqual(secondRun.messagesTossed, 0)
        XCTAssertEqual(secondRun.duplicatesSkipped, 1)
    }

    // MARK: - Binkp Client Full Session Test (CRAM-MD5 + Upload + Download)

    func testBinkpClientPollWithCramMD5AndFileExchange() throws {
        let storage = MailStorage(rootDirectory: tempRoot)
        let settings = InstanceSettings()
        settings.sysopName = "Rudi Timmermans"
        settings.stationName = "AfterShock Point"
        settings.location = "Belgium"
        settings.ftnAddresses = [try FTNAddress(address: "2:292/854.1@fidonet")]
        settings.uplinkFtnAddress = try FTNAddress(address: "2:292/854@fidonet")
        settings.uplinkInetAddress = "boss.example.org"
        settings.uplinkInetPort = 24554
        settings.uplinkPassword = "bosssecret"
        settings.useCramMD5 = true
        settings.connectionTimeout = 10

        // Stage one outbound packet
        let outboundPayload = Data("OUTBOUND-PKT-CONTENT".utf8)
        _ = try storage.writeOutboundFile(data: outboundPayload, filename: "11223344.pkt")

        // Prepare one inbound packet from boss
        let inboundMsg = FidoPackedMessage(
            origAddress: settings.uplinkFtnAddress,
            destAddress: settings.ftnAddresses[0],
            toName: "Rudi Timmermans",
            fromName: "Boss",
            subject: "Inbound via Binkp",
            areaTag: nil,
            body: "Delivered by mock binkd!",
            msgId: "2:292/854 deadbeef"
        )
        let inboundPkt = FidoPacket(
            header: FidoPacketHeader(origAddress: settings.uplinkFtnAddress, destAddress: settings.ftnAddresses[0]),
            messages: [inboundMsg]
        ).serialize()

        let challengeHex = "0102030405060708090a0b0c0d0e0f10"
        let expectedCram = FidoCrypto.binkpCramMD5Response(challengeHex: challengeHex, password: "bosssecret")!

        var receivedOutboundBytes = Data()
        var currentOutboundInfo: BinkpFileInfo?

        let mockTransport = MockBinkpTransport(
            initialIncoming: [
                .command(.mNul, "SYS Mock Boss BBS"),
                .command(.mNul, "ZYZ Boss Sysop"),
                .command(.mNul, "LOC Brussels"),
                .command(.mNul, "VER binkd/1.1a-115/Linux binkp/1.1"),
                .command(.mNul, "OPT CRAM-MD5-\(challengeHex)"),
                .command(.mAdr, "2:292/854@fidonet")
            ],
            onWrite: { frame, transport in
                switch frame {
                case .command(.mPwd, let pwd):
                    if pwd == expectedCram {
                        transport.enqueueIncoming([
                            .command(.mOk, "secure"),
                            .command(.mFile, "deadbeef.pkt \(inboundPkt.count) 1700000000 0"),
                            .data(inboundPkt),
                            .command(.mEob, "")
                        ])
                    } else {
                        transport.enqueueIncoming([.command(.mErr, "Bad password")])
                    }
                case .command(.mFile, let args):
                    currentOutboundInfo = BinkpFileInfo.parse(args)
                    receivedOutboundBytes = Data()
                case .data(let chunk):
                    receivedOutboundBytes.append(chunk)
                    if let info = currentOutboundInfo, Int64(receivedOutboundBytes.count) >= info.size {
                        transport.enqueueIncoming([.command(.mGot, info.formatArgument(includeOffset: false))])
                        currentOutboundInfo = nil
                    }
                default:
                    break
                }
            }
        )

        let client = BinkpClient(settings: settings, storage: storage, transport: mockTransport, logger: { _ in })
        let result = try client.poll()

        XCTAssertEqual(mockTransport.connectedHost, "boss.example.org")
        XCTAssertEqual(mockTransport.connectedPort, 24554)
        XCTAssertTrue(result.usedCramMD5)
        XCTAssertTrue(result.isSecure)
        XCTAssertEqual(result.remoteSystemName, "Mock Boss BBS")
        XCTAssertEqual(result.sentFiles, ["11223344.pkt"])
        XCTAssertEqual(receivedOutboundBytes, outboundPayload)
        XCTAssertEqual(storage.outboundCount(), 0, "Outbound packet must be removed after M_GOT")
        XCTAssertEqual(result.receivedFiles.count, 1)

        // Toss received inbound packet and verify it lands in NETMAIL
        let processor = PacketProcessor(storage: storage, logger: { _ in })
        let summary = processor.processInboundDirectory(settings: settings)
        XCTAssertEqual(summary.messagesTossed, 1)
        let netmail = storage.getMessages(inArea: "NETMAIL")
        XCTAssertEqual(netmail.count, 1)
        XCTAssertEqual(netmail.first?.subject, "Inbound via Binkp")
    }

    // MARK: - Settings Save / Load / Validation Tests

    func testSettingsSaveAndValidateNodeAndBossConfiguration() throws {
        let suiteName = "AftershockSettingsTest_\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var raw = SettingsHelper.RawSettings.defaults()
        raw.sysopName = "Rudi Timmermans"
        raw.stationName = "Belgium Point"
        raw.location = "Antwerp, BE"
        raw.ftnAddrs = "2:292/854.1 2:292/854.2"
        raw.uplinkFtnAddr = "2:292/854"
        raw.uplinkInetAddr = "binkd.example.org"
        raw.uplinkInetPort = "24554"
        raw.uplinkPassword = "sessionpass"
        raw.packetPassword = "PKTPASS"
        raw.useCramMD5 = true
        raw.autoTossAfterPoll = true
        raw.connectionTimeout = "45"
        raw.codepage = "CP437"
        raw.fontSize = 16
        raw.maxMsgNumber = "500"

        let saved = try SettingsHelper.saveSettings(raw, to: defaults)
        XCTAssertEqual(saved.ftnAddresses.count, 2)
        XCTAssertEqual(saved.primaryAddress?.string4D, "2:292/854.1")
        XCTAssertEqual(saved.uplinkFtnAddress.string4D, "2:292/854")
        XCTAssertEqual(saved.effectivePacketPassword, "PKTPASS")
        XCTAssertEqual(saved.connectionTimeout, 45)

        let reloaded = try SettingsHelper.retrieveSettings(from: defaults)
        XCTAssertEqual(reloaded.primaryAddress?.string4D, "2:292/854.1")
        XCTAssertEqual(reloaded.uplinkFtnAddress.string4D, "2:292/854")
        XCTAssertEqual(reloaded.uplinkInetAddress, "binkd.example.org")
        XCTAssertEqual(reloaded.uplinkInetPort, 24554)
        XCTAssertEqual(reloaded.maxMsgNumber, 500)

        // Verify packet password length limit (> 8 chars) is rejected
        raw.packetPassword = "TOOLONGPASSWORD"
        XCTAssertThrowsError(try SettingsHelper.validate(raw)) { error in
            XCTAssertEqual(error as? SettingsHelper.SettingsError, .packetPasswordTooLong)
        }
    }

    // MARK: - Local FidoNet Address Book & Message Composing Tests

    func testAddressBookCRUDAndSearch() throws {
        let abFile = tempRoot.appendingPathComponent("addressbook.json")
        let book = AddressBookStorage(storageFileURL: abFile)

        let boss = try book.save(AddressBookEntry(
            name: "Boss Sysop",
            ftnAddress: "2:292/854",
            systemName: "Belgium Hub BBS",
            notes: "Primary uplink"
        ))
        let point = try book.save(AddressBookEntry(
            name: "Rudi Point",
            ftnAddress: "2:292/854.1",
            systemName: "AfterShock iOS",
            notes: "Mobile point"
        ))

        XCTAssertFalse(boss.isPoint)
        XCTAssertTrue(point.isPoint)
        XCTAssertEqual(book.getEntries().count, 2)
        XCTAssertEqual(book.search(query: "854.1").count, 1)
        XCTAssertEqual(book.search(query: "belgium").first?.id, boss.id)
        XCTAssertEqual(book.find(byAddress: "2:292/854@fidonet")?.id, boss.id)

        // Validation errors
        XCTAssertThrowsError(try book.save(AddressBookEntry(name: "  ", ftnAddress: "2:292/854"))) { error in
            XCTAssertEqual(error as? AddressBookError, .emptyName)
        }
        XCTAssertThrowsError(try book.save(AddressBookEntry(name: "Test", ftnAddress: "not-an-address"))) { error in
            XCTAssertEqual(error as? AddressBookError, .invalidFTNAddress)
        }

        // Delete entry
        book.delete(id: boss.id)
        XCTAssertEqual(book.getEntries().count, 1)
        XCTAssertEqual(book.getEntries().first?.id, point.id)
    }

    func testComposeAndPackNetmailFromAddressBook() throws {
        let storage = MailStorage(rootDirectory: tempRoot)
        let processor = PacketProcessor(storage: storage, logger: { _ in })

        let settings = InstanceSettings()
        settings.sysopName = "Rudi Timmermans"
        settings.stationName = "AfterShock Point"
        settings.location = "Antwerp, BE"
        settings.origin = "My Belgium Point"
        settings.tearline = "AfterShock Custom"
        settings.ftnAddresses = [try FTNAddress(address: "2:292/854.1")]
        settings.uplinkFtnAddress = try FTNAddress(address: "2:292/854")
        settings.uplinkInetAddress = "boss.example.org"
        settings.uplinkInetPort = 24554
        settings.packetPassword = "PKTPW"
        settings.codepage = "CP437"

        let contact = AddressBookEntry(name: "Friend Sysop", ftnAddress: "2:292/100.5")
        let dest = try XCTUnwrap(contact.parsedAddress)

        let result = try processor.composeAndPackMessage(
            areaTag: MailStorage.netmailTag,
            toName: contact.name,
            destAddress: dest,
            subject: "Hello from iOS",
            body: "Testing outbound Netmail.",
            settings: settings
        )

        XCTAssertEqual(storage.outboundCount(), 1)
        // Sent Netmail must be stored in dedicated SENT_NETMAIL folder, not general NETMAIL
        XCTAssertEqual(result.storedMessage.areaTag, MailStorage.sentNetmailTag)
        XCTAssertEqual(storage.getMessages(inArea: MailStorage.netmailTag).count, 0)
        XCTAssertEqual(storage.getMessages(inArea: MailStorage.sentNetmailTag).count, 1)
        XCTAssertTrue(result.storedMessage.body.contains("--- AfterShock Custom"))
        XCTAssertTrue(result.storedMessage.body.contains(" * Origin: My Belgium Point (2:292/854.1)"))

        let rawPkt = try Data(contentsOf: result.packetURL)
        let parsed = try FidoPacket.parse(data: rawPkt, defaultCodepage: .cp437)
        XCTAssertEqual(parsed.header.password, "PKTPW")
        XCTAssertEqual(parsed.messages.count, 1)
        XCTAssertTrue(parsed.messages[0].isNetmail)
        XCTAssertEqual(parsed.messages[0].toName, "Friend Sysop")
        XCTAssertEqual(parsed.messages[0].destAddress.string4D, "2:292/100.5")
        XCTAssertEqual(parsed.messages[0].origAddress.string4D, "2:292/854.1")
        XCTAssertEqual(parsed.messages[0].tearline, "--- AfterShock Custom")
        XCTAssertEqual(parsed.messages[0].originLine, " * Origin: My Belgium Point (2:292/854.1)")
    }

    func testTearlineOriginNoDuplicationAndNetmailReplyCleanup() throws {
        let storage = MailStorage(rootDirectory: tempRoot)
        let processor = PacketProcessor(storage: storage, logger: { _ in })

        // Verify stripping parenthesized numbers preserves FTN addresses and text
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbers(from: "Re(2): Hello"), "Re: Hello")
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbers(from: "Re (12): Hello (3)"), "Re: Hello")
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbers(from: "Sysop (2)"), "Sysop")
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbers(from: "Sysop (2:292/854)"), "Sysop (2:292/854)")
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbers(from: "Hello (Belgium)"), "Hello (Belgium)")

        // Verify stripping parenthesized numbers in Netmail body preserves indentation, newlines, and FTN addresses
        let sampleNetmailBody = """
        From: Rudi Timmermans on 2:292/140
        Light System in Somewhere
          To: Arefix on 2:292/854  Many-
        Glacier (362) in Mortsel B
         * Origin: Many-Glacier (2:292/854)
        """
        let expectedCleanBody = """
        From: Rudi Timmermans on 2:292/140
        Light System in Somewhere
          To: Arefix on 2:292/854  Many-
        Glacier in Mortsel B
         * Origin: Many-Glacier (2:292/854)
        """
        XCTAssertEqual(PacketProcessor.stripParenthesizedNumbersInBody(sampleNetmailBody), expectedCleanBody)

        // Toss an inbound Netmail reply with parenthesized numbers in header/subject/body
        let orig = try FTNAddress(address: "2:292/854")
        let dest = try FTNAddress(address: "2:292/854.1")
        let replyMsg = FidoPackedMessage(
            origAddress: orig,
            destAddress: dest,
            toName: "Rudi Timmermans (1)",
            fromName: "Boss Sysop (2)",
            subject: "Re(2): Node Status (4)",
            areaTag: nil,
            body: sampleNetmailBody,
            msgId: "2:292/854 1122aabb"
        )
        let pktData = FidoPacket(header: FidoPacketHeader(origAddress: orig, destAddress: dest), messages: [replyMsg]).serialize()
        _ = try storage.saveInboundFile(data: pktData, filename: "reply.pkt")
        let summary = processor.processInboundDirectory(settings: nil)
        XCTAssertEqual(summary.messagesTossed, 1)

        let netmail = storage.getMessages(inArea: MailStorage.netmailTag)
        XCTAssertEqual(netmail.count, 1)
        XCTAssertEqual(netmail.first?.fromName, "Boss Sysop")
        XCTAssertEqual(netmail.first?.toName, "Rudi Timmermans")
        XCTAssertEqual(netmail.first?.subject, "Re: Node Status")
        XCTAssertEqual(netmail.first?.body, expectedCleanBody)

        // Verify multi-line header text and signature persist intact with newlines
        let templateSuite = "AftershockMultilineTest_\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: templateSuite) {
            defer { defaults.removePersistentDomain(forName: templateSuite) }
            var raw = SettingsHelper.RawSettings.defaults()
            raw.sysopName = "Rudi Timmermans"
            raw.stationName = "AfterShock Point"
            raw.location = "Belgium"
            raw.ftnAddrs = "2:292/140"
            raw.uplinkFtnAddr = "2:292/854"
            raw.uplinkInetAddr = "boss.example.org"
            raw.newMessageHeader = "Hello %to%,\nHow are you?"
            raw.replyHeader = "On %date%,\n%from% wrote:"
            raw.signature = "Best regards,\nRudi"

            _ = try SettingsHelper.saveSettings(raw, to: defaults)
            let reloaded = try SettingsHelper.retrieveSettings(from: defaults)
            XCTAssertEqual(reloaded.newMessageHeader, "Hello %to%,\nHow are you?")
            XCTAssertEqual(reloaded.replyHeader, "On %date%,\n%from% wrote:")
            XCTAssertEqual(reloaded.signature, "Best regards,\nRudi")
        }

        // Verify pre-filled tearline & origin in editor body are NOT duplicated when packing
        let settings = InstanceSettings()
        settings.sysopName = "Rudi Timmermans"
        settings.stationName = "AfterShock Point"
        settings.location = "Antwerp, BE"
        settings.origin = "AfterShock iOS"
        settings.tearline = "AfterShock/iOS 1.2"
        settings.ftnAddresses = [dest]
        settings.uplinkFtnAddress = orig
        settings.uplinkInetAddress = "boss.example.org"
        settings.uplinkInetPort = 24554

        let prefilledBody = "Hello echo!\n\n--- AfterShock/iOS 1.2\n * Origin: AfterShock iOS (2:292/854.1)"
        let echoPacked = try processor.composeAndPackMessage(
            areaTag: "FIDOTEST",
            toName: "All",
            destAddress: nil,
            subject: "Echo Origin Check",
            body: prefilledBody,
            settings: settings
        )
        let tearMatches = echoPacked.storedMessage.body.components(separatedBy: "--- AfterShock/iOS 1.2").count - 1
        let originMatches = echoPacked.storedMessage.body.components(separatedBy: " * Origin: AfterShock iOS (2:292/854.1)").count - 1
        XCTAssertEqual(tearMatches, 1)
        XCTAssertEqual(originMatches, 1)
    }

    func testSentNetmailMigrationAndAppearanceModeSettings() throws {
        // Seed an outbound message directly inside NETMAIL, then re-open MailStorage to verify migration
        let initialStorage = MailStorage(rootDirectory: tempRoot)
        let legacyOutbound = StoredMessage(
            areaTag: MailStorage.netmailTag,
            fromName: "Rudi",
            toName: "Boss",
            fromAddress: "2:292/854.1",
            toAddress: "2:292/854",
            subject: "Legacy Outbound",
            date: Date(),
            dateString: "29 Dec 26  10:00:00",
            body: "Sent before v1.2",
            kludges: [],
            msgId: "2:292/854.1 dead0001",
            replyId: nil,
            isRead: true,
            isOutbound: true,
            isSent: true
        )
        _ = initialStorage.addMessages([legacyOutbound])

        let migratedStorage = MailStorage(rootDirectory: tempRoot)
        XCTAssertEqual(migratedStorage.getMessages(inArea: MailStorage.netmailTag).count, 0)
        XCTAssertEqual(migratedStorage.getMessages(inArea: MailStorage.sentNetmailTag).count, 1)
        XCTAssertEqual(migratedStorage.getMessages(inArea: MailStorage.sentNetmailTag).first?.subject, "Legacy Outbound")

        // Verify SENT_NETMAIL cannot be deleted and does not count as an echo area
        migratedStorage.deleteArea(tag: MailStorage.sentNetmailTag)
        XCTAssertTrue(migratedStorage.getAreas().contains(where: { $0.tag == MailStorage.sentNetmailTag }))
        XCTAssertEqual(migratedStorage.getAreas().filter { !$0.isNetmailFolder }.count, 0)

        // Verify Dark Mode appearance setting persistence
        let suiteName = "AftershockAppearanceTest_\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SettingsHelper.loadRawSettings(from: defaults).appearanceMode, "system")
        SettingsHelper.persistAppearancePreferences(fontSize: 18, useFixedWidthFont: true, appearanceMode: "dark", to: defaults)
        let loaded = SettingsHelper.loadRawSettings(from: defaults)
        XCTAssertEqual(loaded.fontSize, 18)
        XCTAssertTrue(loaded.useFixedWidthFont)
        XCTAssertEqual(loaded.appearanceMode, "dark")
    }

    // MARK: - Scheduled Auto-Poll Tests

    func testScheduledPollTimeAndNextFireDate() throws {
        let parsed = try ScheduledPollTime.parseList("20:00, 08:00, 08:00, 14:30")
        XCTAssertEqual(parsed.map { $0.formatted }, ["08:00", "14:30", "20:00"])
        XCTAssertEqual(ScheduledPollTime.formatList(parsed), "08:00, 14:30, 20:00")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        // At 10:00 UTC, next poll should be today at 14:30 UTC
        let morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10, minute: 0, second: 0))!
        let nextSameDay = try XCTUnwrap(PollScheduler.nextFireDate(from: morning, times: parsed, calendar: cal))
        let comps1 = cal.dateComponents([.day, .hour, .minute], from: nextSameDay)
        XCTAssertEqual(comps1.day, 29)
        XCTAssertEqual(comps1.hour, 14)
        XCTAssertEqual(comps1.minute, 30)

        // At 21:00 UTC, all today's slots passed -> next poll should be tomorrow at 08:00 UTC
        let lateNight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 21, minute: 0, second: 0))!
        let nextTomorrow = try XCTUnwrap(PollScheduler.nextFireDate(from: lateNight, times: parsed, calendar: cal))
        let comps2 = cal.dateComponents([.day, .hour, .minute], from: nextTomorrow)
        XCTAssertEqual(comps2.day, 30)
        XCTAssertEqual(comps2.hour, 8)
        XCTAssertEqual(comps2.minute, 0)

        // Empty schedule returns nil
        XCTAssertNil(PollScheduler.nextFireDate(from: morning, times: [], calendar: cal))

        // Invalid time string throws badAutoPollTimes
        XCTAssertThrowsError(try ScheduledPollTime.parseList("25:99")) { error in
            XCTAssertEqual(error as? SettingsHelper.SettingsError, .badAutoPollTimes)
        }
    }

    func testAutoPollSettingsValidation() throws {
        var raw = SettingsHelper.RawSettings.defaults()
        raw.sysopName = "Rudi"
        raw.stationName = "Point"
        raw.location = "Belgium"
        raw.ftnAddrs = "2:292/854.1"
        raw.uplinkFtnAddr = "2:292/854"
        raw.uplinkInetAddr = "binkd.example.org"
        raw.autoPollEnabled = true
        raw.autoPollTimes = "06:00, 18:30"

        let validated = try SettingsHelper.validate(raw)
        XCTAssertTrue(validated.autoPollEnabled)
        XCTAssertEqual(validated.autoPollTimes.map { $0.formatted }, ["06:00", "18:30"])

        // Enabling auto-poll with empty schedule must fail with .noAutoPollTimes
        raw.autoPollTimes = ""
        XCTAssertThrowsError(try SettingsHelper.validate(raw)) { error in
            XCTAssertEqual(error as? SettingsHelper.SettingsError, .noAutoPollTimes)
        }
    }

    func testAreaDescriptionUnreadCountsAndFixedWidthFont() throws {
        let storage = MailStorage(rootDirectory: tempRoot)
        storage.ensureAreaExists(tag: "AFTERSHOCK", description: "AfterShock Support Echo")

        var areas = storage.getAreas()
        let echo = try XCTUnwrap(areas.first(where: { $0.tag == "AFTERSHOCK" }))
        XCTAssertEqual(echo.areaDescription, "AfterShock Support Echo")

        storage.updateAreaDescription(tag: "AFTERSHOCK", description: "Updated Description")
        areas = storage.getAreas()
        XCTAssertEqual(areas.first(where: { $0.tag == "AFTERSHOCK" })?.areaDescription, "Updated Description")

        let netMsg = StoredMessage(
            areaTag: MailStorage.netmailTag,
            fromName: "Boss",
            toName: "Rudi",
            fromAddress: "2:292/854",
            toAddress: "2:292/854.1",
            subject: "Netmail Test",
            date: Date(),
            dateString: "26 Oct 13  17:44:00",
            body: "Hello",
            kludges: [],
            msgId: "2:292/854 00000001",
            replyId: nil,
            isRead: false
        )
        let echoMsg = StoredMessage(
            areaTag: "AFTERSHOCK",
            fromName: "Rudi Timmermans",
            toName: "All",
            fromAddress: "1:1/140",
            toAddress: "1:1/140",
            subject: "The Echo",
            date: Date(),
            dateString: "26 Oct 13  17:44:00",
            body: "Hi All!",
            kludges: [],
            msgId: "1:1/140 00000002",
            replyId: nil,
            isRead: false
        )
        _ = storage.addMessages([netMsg, echoMsg])
        let counts = storage.totalUnreadCounts()
        XCTAssertEqual(counts.netmail, 1)
        XCTAssertEqual(counts.echoes, 1)

        // Verify useFixedWidthFont defaults to false and persists when enabled
        let suiteName = "AftershockFontTest_\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var raw = SettingsHelper.RawSettings.defaults()
        XCTAssertFalse(raw.useFixedWidthFont)
        raw.sysopName = "Rudi"
        raw.stationName = "Point"
        raw.location = "Belgium"
        raw.ftnAddrs = "2:292/854.1"
        raw.uplinkFtnAddr = "2:292/854"
        raw.uplinkInetAddr = "binkd.example.org"
        raw.useFixedWidthFont = true

        let saved = try SettingsHelper.saveSettings(raw, to: defaults)
        XCTAssertTrue(saved.useFixedWidthFont)
        let reloaded = try SettingsHelper.retrieveSettings(from: defaults)
        XCTAssertTrue(reloaded.useFixedWidthFont)
    }

    func testPollCrashSafetyRegressions() {
        // Negative file size in malformed M_FILE must be rejected
        XCTAssertNil(BinkpFileInfo.parse("bad.pkt -5 1700000000 0"))
        XCTAssertNotNil(BinkpFileInfo.parse("good.pkt 0 1700000000 0"))

        // Concurrent rapid logging and snapshot reading must stay consistent without crashing
        let group = DispatchGroup()
        let bgQueue = DispatchQueue(label: "com.asvcorp.Aftershock.TestBurst", attributes: .concurrent)
        for i in 0..<50 {
            group.enter()
            bgQueue.async {
                Logger.instance.log(message: "Burst line \(i)")
                _ = Logger.instance.snapshot().map { $0.formattedLine }
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 5.0), .success)
        XCTAssertFalse(Logger.instance.snapshot().isEmpty)

        // Truncated/corrupt ZIP data must throw rather than trap
        XCTAssertThrowsError(try ZipBundleExtractor.extract(data: Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0xFF, count: 18))))
    }
}
