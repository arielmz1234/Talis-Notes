import Foundation
import Testing
@testable import TaliCore

struct ICloudNamesTests {
  @Test func aNotebooksFileNameCarriesWhatDriveKeepsBesideIt() throws {
    let name = try #require(ICloudNames.data(kind: CloudPlan.Kind.notebook, notebook: "nb-1", updated: 1_700_000_000_123, device: "dev-9"))
    let r = try #require(ICloudNames.remote(fileName: name))
    #expect(r.kind == CloudPlan.Kind.notebook)
    #expect(r.notebook == "nb-1")
    #expect(r.updated == 1_700_000_000_123)
    #expect(r.device == "dev-9")
    #expect(r.id == "Backups/" + name)
  }

  @Test func aNamedFileShowsTheNotebooksNameAndStillCarriesItsProperties() throws {
    let name = try #require(ICloudNames.data(kind: CloudPlan.Kind.notebook, notebook: "nb-1", updated: 7, device: "dev", title: "Statics: week 2/3 [draft].zip"))
    #expect(name.hasPrefix("Statics- week 2-3 -draft- ["))
    #expect(!name.contains("/"))
    let r = try #require(ICloudNames.remote(fileName: name, in: ICloudNames.backupFolder))
    #expect(r.kind == CloudPlan.Kind.notebook)
    #expect(r.notebook == "nb-1")
    #expect(r.updated == 7)
    #expect(r.device == "dev")
    #expect(r.id == "Documents/Backup files/" + name)
    let s = try #require(ICloudNames.data(kind: CloudPlan.Kind.settings, notebook: nil, updated: 9, device: "d", title: "Tali's Notes settings.zip"))
    #expect(s == "Tali's Notes settings [s~9~d].zip")
    #expect(ICloudNames.remote(fileName: s)?.kind == CloudPlan.Kind.settings)
    // Something else she put there, brackets or not, isn't ours.
    #expect(ICloudNames.parse("Holiday [photos].zip") == nil)
    #expect(ICloudNames.parse(".hidden [n~a~1~d].zip") != nil)
  }

  @Test func theSettingsFileToo() throws {
    let name = try #require(ICloudNames.data(kind: CloudPlan.Kind.settings, notebook: nil, updated: 42, device: "d"))
    let r = try #require(ICloudNames.remote(fileName: name))
    #expect(r.kind == CloudPlan.Kind.settings)
    #expect(r.notebook == nil)
    #expect(r.updated == 42)
    #expect(r.device == "d")
  }

  @Test func oddCharactersInIdsAndNamesComeBackTheSame() throws {
    let name = try #require(ICloudNames.data(kind: CloudPlan.Kind.notebook, notebook: "a~b/c%d:e", updated: 1, device: "x~y"))
    #expect(!name.contains("/"))
    let r = try #require(ICloudNames.remote(fileName: name))
    #expect(r.notebook == "a~b/c%d:e")
    #expect(r.device == "x~y")
    let marker = ICloudNames.marker(notebook: "n~1", pdfName: "Beams ~ 100% / 2.pdf")
    #expect(!marker.contains("/"))
    let p = try #require(ICloudNames.remote(fileName: marker))
    #expect(p.kind == CloudPlan.Kind.pdf)
    #expect(p.notebook == "n~1")
    #expect(p.name == "Beams ~ 100% / 2.pdf")
    #expect(ICloudNames.marker(ofId: p.id) == marker)
  }

  @Test func otherFilesAreNotOurs() {
    #expect(ICloudNames.remote(fileName: "notes.txt") == nil)
    #expect(ICloudNames.remote(fileName: "n~a~notanumber~d.zip") == nil)
    #expect(ICloudNames.remote(fileName: "n~a~1~d") == nil)
    #expect(ICloudNames.data(kind: CloudPlan.Kind.pdf, notebook: "a", updated: 1, device: "d") == nil)
  }

  @Test func twoDevicesFilesForOneNotebookKeepTheNewest() {
    let older = CloudPlan.Remote(id: "Backups/1", name: "1", kind: CloudPlan.Kind.notebook, notebook: "a", updated: 10, device: "ipad")
    let newer = CloudPlan.Remote(id: "Backups/2", name: "2", kind: CloudPlan.Kind.notebook, notebook: "a", updated: 20, device: "iphone")
    let other = CloudPlan.Remote(id: "Backups/3", name: "3", kind: CloudPlan.Kind.notebook, notebook: "b", updated: 5, device: "ipad")
    let s1 = CloudPlan.Remote(id: "Backups/4", name: "4", kind: CloudPlan.Kind.settings, updated: 7, device: "ipad")
    let s2 = CloudPlan.Remote(id: "Backups/5", name: "5", kind: CloudPlan.Kind.settings, updated: 9, device: "iphone")
    let (keep, stale) = ICloudNames.newestOnly([older, other, s1, newer, s2])
    #expect(keep.map(\.id) == ["Backups/3", "Backups/2", "Backups/5"])
    #expect(Set(stale.map(\.id)) == ["Backups/1", "Backups/4"])
  }

  @Test func pdfNamesAreKeptApart() {
    #expect(ICloudNames.pdfName("Beams.pdf") == "Beams.pdf")
    #expect(ICloudNames.pdfName("") == "Untitled.pdf")
    #expect(ICloudNames.pdfName("a:b") == "a-b.pdf")
    #expect(ICloudNames.pdfName(String(repeating: "x", count: 200)).count == 84)
    #expect(ICloudNames.unique("Beams.pdf", taken: ["Other.pdf"]) == "Beams.pdf")
    #expect(ICloudNames.unique("Beams.pdf", taken: ["beams.pdf", "Beams (2).pdf"]) == "Beams (3).pdf")
  }

  @Test func placeholdersReadAsTheirRealNames() {
    #expect(ICloudNames.realName(".s~1~d.zip.icloud") == "s~1~d.zip")
    #expect(ICloudNames.realName("s~1~d.zip") == "s~1~d.zip")
  }
}
