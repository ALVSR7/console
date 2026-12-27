import Darwin
import Testing

@testable import Activity

/// Quitting too much would close apps the user has open.
struct BackgroundAppTests {
    private func record(_ path: String, type: String = "UIElement") -> LaunchRecord {
        LaunchRecord(#"{ "ApplicationType"="\#(type)", "LSASN"=ASN:0x0-0x1:, "LSBundlePath"="\#(path)" }"#)!
    }

    @Test func readsWhatAnAppLeftRunning() throws {
        let record = try #require(
            LaunchRecord(
                """
                { "ApplicationType"="Foreground", "LSASN"=ASN:0x0-0x84084:, "LSApplicationChildApplicationASNsArrayKey"=( ASN:0x0-0x85085:, ASN:0x0-0x86086:), "LSApplicationCoalitionPIDsKey"=( 412, 415), "LSApplicationRelatedApplicationASNsArrayKey"=( ASN:0x0-0x70070:), "LSApplicationRelatedApplicationCoalitionPIDsArrayKey"=( 398), "LSBundlePath"="/Applications/Chat (Beta), new.app" }
                ---
                """))
        #expect(record.id == "ASN:0x0-0x84084:")
        #expect(record.path == "/Applications/Chat (Beta), new.app")
        #expect(record.started == [412, 415, 398])
        #expect(record.children == ["ASN:0x0-0x85085:", "ASN:0x0-0x86086:", "ASN:0x0-0x70070:"])
        #expect(record.isRegular)
    }

    @Test func takesOnlyRealProcessNumbers() throws {
        let record = try #require(
            LaunchRecord(
                #"{ "LSASN"=ASN:0x0-0x1:, "LSApplicationCoalitionPIDsKey"=( -412, 0, 1, x7, 88), "LSBundlePath"=[ NULL ] }"#
            ))
        #expect(record.started == [88])
        #expect(LaunchRecord("")?.id == nil)
    }

    @Test func findsIDsWithOrWithoutAName() {
        let ids = LaunchRecord.ids(in: "ASN:0x0-0xceb3ea7-\"Chat\": \nASN:0x0-0x12:")
        #expect(ids == ["ASN:0x0-0xceb3ea7:", "ASN:0x0-0x12:"])
    }

    @Test func endsOnlyHelpersInsideTheApp() {
        let app = "/Applications/Chat.app"
        #expect(BackgroundApp.isHelper(record("\(app)/Contents/Frameworks/Chat Helper.app"), of: app))
        #expect(!BackgroundApp.isHelper(record("\(app)/Contents/Chat Viewer.app", type: "Foreground"), of: app))
        for path in ["/Applications/Notes.app", "/Applications/Chat.app.old/Chat.app", "/Users/me/Library/Tray.app"] {
            #expect(!BackgroundApp.isHelper(record(path), of: app), "\(path)")
        }
    }

    @Test func leavesOpenAppsAndMacOSAlone() {
        // Terminal was quit. From it, the user had started a server, and an editor that's still open.
        let paths: [pid_t: String] = [
            20: "/opt/homebrew/bin/node", 30: "/Applications/Editor.app/Contents/MacOS/Editor",
            31: "/opt/homebrew/bin/node", 32: "/bin/zsh", 40: "/Applications/Editor.app/Contents/crash_reporter",
            50: "/System/Library/Frameworks/Metal.framework/XPCServices/MTLCompilerService",
            51: "/Library/Apple/System/Library/CoreServices/Helper",
        ]
        let parents: [pid_t: pid_t] = [20: 1, 30: 1, 31: 32, 32: 30, 40: 1, 50: 1, 51: 1]
        let left = paths.keys.filter {
            !BackgroundApp.belongsToAnother(
                $0, open: ["/Applications/Editor.app"], path: { paths[$0] }, parent: { parents[$0] })
        }
        #expect(left == [20])
    }

    @Test func asksFirstWhenToolsWouldEndToo() {
        func app(_ leftovers: [BackgroundApp.Leftover]) -> BackgroundApp {
            BackgroundApp(id: "ASN:0x0-0x1:", path: "/Applications/Chat.app", leftovers: leftovers)
        }
        let helper = BackgroundApp.Leftover(pid: 10, started: 1, name: "Chat Helper", bytes: 100, isItsOwn: true)
        let tool = BackgroundApp.Leftover(pid: 11, started: 1, name: "node", bytes: 50, isItsOwn: false)
        #expect(!app([helper]).hasTools)
        #expect(app([helper, tool, tool]).hasTools)
        #expect(app([tool, helper, tool]).names == "Chat Helper, node")
        #expect(app([helper, tool, tool]).bytes == 200)
    }
}
