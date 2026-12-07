import CloudKit
import Foundation
import Testing
@testable import Transactions

/// What can be tested of sharing without iCloud (docs/PLAN.md, 3.3 and 3.4). The flow itself needs two real Apple
/// IDs on two devices.
@MainActor
@Suite("Household sharing")
struct HouseholdSharingTests {
    let zone = CKRecordZone.ID(zoneName: CloudZone.householdName, ownerName: "_ownerRecord")

    @Test func membershipIsStoredAndLoaded() throws {
        let defaults = try #require(UserDefaults(suiteName: "HouseholdSharingTests"))
        defaults.removePersistentDomain(forName: "HouseholdSharingTests")
        #expect(HouseholdMembership.load(from: defaults) == nil)

        let membership = HouseholdMembership(zoneID: zone, userRecordName: "_partnerRecord", displayName: "Kim")
        HouseholdMembership.store(membership, in: defaults)
        let loaded = try #require(HouseholdMembership.load(from: defaults))
        #expect(loaded == membership)
        #expect(loaded.zoneID == zone)

        HouseholdMembership.store(nil, in: defaults)
        #expect(HouseholdMembership.load(from: defaults) == nil)
    }

    @Test func eachHouseholdHasItsOwnFolder() {
        let first = HouseholdMembership(zoneID: zone, userRecordName: "_me")
        let other = HouseholdMembership(zoneID: CKRecordZone.ID(zoneName: CloudZone.householdName, ownerName: "_someoneElse"), userRecordName: "_me")
        #expect(first.directory != other.directory)
        #expect(first.databaseURL.deletingLastPathComponent() == first.directory)
        #expect(first.sharedEngineStateURL.deletingLastPathComponent() == first.directory)
        #expect(first.directory.deletingLastPathComponent().lastPathComponent == "Households")
    }

    @Test func folderNameIsAlwaysPlain() {
        let odd = HouseholdMembership(zoneID: CKRecordZone.ID(zoneName: "Household", ownerName: "../evil/name"), userRecordName: "_me")
        #expect(!odd.directory.lastPathComponent.contains("/"))
        #expect(odd.directory.deletingLastPathComponent().lastPathComponent == "Households")
    }

    @Test func olderStoredMembershipWithoutNameStillLoads() throws {
        let json = #"{"zoneName":"Household","ownerName":"_owner","userRecordName":"_me"}"#
        let membership = try JSONDecoder().decode(HouseholdMembership.self, from: Data(json.utf8))
        #expect(membership.displayName == nil)
    }

    @Test func joiningParticipantGetsTheirChosenNameAndRecordName() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partnerRecord")
        try await HouseholdSeeder(
            repositories: dependencies.repositories, role: .participant, userRecordName: "_partnerRecord", displayName: "Kim"
        ).seed()
        let members = try await dependencies.repositories.members.fetchAll()
        #expect(members.count == 1)
        #expect(members.first?.displayName == "Kim")
        #expect(members.first?.userRecordName == "_partnerRecord")
        #expect(try await dependencies.repositories.categories.fetchAll().isEmpty)
    }

    @Test func ownerAndParticipantMembersDontCollide() async throws {
        // The owner's member arrives from iCloud, then the participant adds their own with the other colour.
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partnerRecord")
        try await dependencies.repositories.members.save(Member(userRecordName: CKCurrentUserDefaultName, displayName: "Andreas", colorIndex: 0))
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        #expect(me.userRecordName == "_partnerRecord")
        #expect(me.colorIndex == 1)
        #expect(dependencies.memberStore.members.count == 2)
        // Different user record names are never merged.
        await dependencies.memberService.deduplicateMembers()
        #expect(try await dependencies.repositories.members.fetchAll().count == 2)
    }
}
