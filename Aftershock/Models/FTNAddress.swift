//
//  FTNAddress.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 24/03/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation

/// A FRL-1002 compliant Fidonet address
public class FTNAddress: Equatable, Hashable, CustomStringConvertible {

    public static let defaultZone = 1
    public static let defaultDomain = "fidonet"

    enum FTNAddressError: Error {
        case missingNodeField
        case extraSlashCharacter
        case extraColonCharacter
        case invalidZoneValue
        case invalidNetValue
        case extraAtCharacter
        case extraDotCharacter
        case invalidPointValue
        case invalidNodeValue
        case zoneOutOfRange
        case netOutOfRange
        case nodeOutOfRange
        case pointOutOfRange
        case domainTooLong
        case domainWithInvalidCharacters
    }

    var zone: Int
    var net: Int
    var node: Int
    var point: Int
    var domain: String

    public init() {
        zone = FTNAddress.defaultZone
        net = 0
        node = 0
        point = 0
        domain = FTNAddress.defaultDomain
    }

    public init(zone: Int, net: Int, node: Int, point: Int = 0, domain: String = FTNAddress.defaultDomain) {
        self.zone = zone
        self.net = net
        self.node = node
        self.point = point
        self.domain = domain.isEmpty ? FTNAddress.defaultDomain : domain
    }

    /// Init object from another instance of FTNAddress
    public init (_ otherAddress: FTNAddress) {
        self.zone = otherAddress.zone
        self.net = otherAddress.net
        self.node = otherAddress.node
        self.point = otherAddress.point
        self.domain = otherAddress.domain
    }

    /// Init object from textual representation of FTN address
    public init(address: String) throws {

        let trimmedAddress = address.trimmingCharacters(in: .whitespaces)

        // FTN address has two required fields: network //
        // and node. They are separated by slash symbol //
        let parts = trimmedAddress.components(separatedBy: "/")

        if parts.count < 2 {
            throw FTNAddressError.missingNodeField
        }

        if parts.count > 2 {
            throw FTNAddressError.extraSlashCharacter
        }

        // First element of array contains optional //
        // zone and network divided by colon symbol //
        let zoneAndNet = parts[0].components(separatedBy: ":")

        if zoneAndNet.count > 2 {
            throw FTNAddressError.extraColonCharacter
        }

        if zoneAndNet.count == 2 {
            // Both zone and net are present //
            if let parsedZone = Int(zoneAndNet[0]) {
                zone = parsedZone
            } else {
                throw FTNAddressError.invalidZoneValue
            }

            if let parsedNet = Int(zoneAndNet[1]) {
                net = parsedNet
            } else {
                throw FTNAddressError.invalidNetValue
            }

        } else {
            // Only net is specified in the address //
            zone = FTNAddress.defaultZone
            if let parsedNet = Int(zoneAndNet[0]) {
                net = parsedNet
            } else {
                throw FTNAddressError.invalidNetValue
            }
        }

        // Now parse node, optinal point and optional domain //
        let addrAndDomain = parts[1].components(separatedBy: "@")
        if addrAndDomain.count > 2 {
            throw FTNAddressError.extraAtCharacter
        }

        if addrAndDomain.count == 2 {
            // Domain is specified in the address //
            domain = addrAndDomain[1]
        } else {
            domain = FTNAddress.defaultDomain
        }

        // Finally, get node and optional point fields //
        let nodeAndPoint = addrAndDomain[0].components(separatedBy: ".")
        if nodeAndPoint.count > 2 {
            throw FTNAddressError.extraDotCharacter
        }

        if (nodeAndPoint.count == 2) {
            // point field present in the address //
            if let parsedPoint = Int(nodeAndPoint[1]) {
                point = parsedPoint
            } else {
                throw FTNAddressError.invalidPointValue
            }
        } else {
            point = 0
        }

        if let parsedNode = Int(nodeAndPoint[0]) {
            node = parsedNode
        } else {
            throw FTNAddressError.invalidNodeValue
        }

        // Unfortunately, observers cannot throw errors. //
        // So, do some validation after address parsing. //
        if zone < 1 || zone > 32767 {
            throw FTNAddressError.zoneOutOfRange
        }

        if net < 1 || net > 32767 {
            throw FTNAddressError.netOutOfRange
        }

        if node < -1 || node > 32767 {
            throw FTNAddressError.nodeOutOfRange
        }

        if point < 0 || point > 32767 {
            throw FTNAddressError.pointOutOfRange
        }

        if domain.count > 8 {
            throw FTNAddressError.domainTooLong
        }

        for char in domain.utf8 {
            // non-control ASCII excluding dot //
            if (char <= 32 || char >= 127 || char == 46) {
                throw FTNAddressError.domainWithInvalidCharacters
            }
        }
    }

    public var isPoint: Bool {
        return point > 0
    }

    /// Returns the boss node (point = 0) corresponding to this address.
    public var bossAddress: FTNAddress {
        return FTNAddress(zone: zone, net: net, node: node, point: 0, domain: domain)
    }

    /// 3D representation: zone:net/node
    public var string3D: String {
        return "\(zone):\(net)/\(node)"
    }

    /// 4D representation: zone:net/node[.point]
    public var string4D: String {
        if point > 0 {
            return "\(zone):\(net)/\(node).\(point)"
        }
        return string3D
    }

    /// 5D representation: zone:net/node[.point]@domain
    public var string5D: String {
        let dom = domain.isEmpty ? FTNAddress.defaultDomain : domain
        return "\(string4D)@\(dom)"
    }

    public var description: String {
        return string4D
    }

    /// Checks whether zone, net, node, and point match (ignoring domain case).
    public func matches4D(_ other: FTNAddress) -> Bool {
        return zone == other.zone && net == other.net && node == other.node && point == other.point
    }

    public static func == (lhs: FTNAddress, rhs: FTNAddress) -> Bool {
        return lhs.zone == rhs.zone &&
            lhs.net == rhs.net &&
            lhs.node == rhs.node &&
            lhs.point == rhs.point &&
            lhs.domain.lowercased() == rhs.domain.lowercased()
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(zone)
        hasher.combine(net)
        hasher.combine(node)
        hasher.combine(point)
        hasher.combine(domain.lowercased())
    }
}
