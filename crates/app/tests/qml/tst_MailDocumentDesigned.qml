import QtQuick
import Hyperbox.Ui
import Hyperbox.Render
import "../../../ui/tests/support"

// What designed mail relies on: a list without padding starts at its text's edge, one that sets
// nothing keeps its indent, a background image repeats along its box, and one that would repeat
// very often is stretched.
Item {
    id: test
    width: 600
    height: 400
    readonly property bool busy: driver.busy
    readonly property string image: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAoAAAAFCAIAAADzBuo/AAAAEklEQVR4nGP4z8CAB+GTo7U0AEcnMc9o0FB3AAAAAElFTkSuQmCC"
    function check(ok, msg) { if (!ok) console.error("FAIL: " + msg) }
    function strip(width, repeat) {
        return "<div style=\"width:" + width + "px;height:5px;background:url(" + image + ") " + repeat + "\"></div>"
    }
    MailDocument {
        id: page
        width: 600
        html: "<!DOCTYPE html><html><head><style>body{margin:0}</style></head><body><ul style='padding:0'><li>bare</li></ul><ul><li>plain</li></ul>"
            + "<ul style='padding-left:20px'><li>own</li></ul><ul dir='rtl' style='padding:0;width:300px'><li>right</li></ul>"
            + test.strip(95, "repeat-x") + test.strip(95, "no-repeat") + test.strip(600, "repeat-x") + "</body></html>"
    }
    StepDriver {
        id: driver
        timeout: 8000
        steps: [
            { what: "lists and backgrounds are where browsers show them", until: () => page.measured && page.ops().some(o => o.op === "image"), then: () => {
                const at = ["bare", "plain", "own"].map(word => Math.round(page.probe(word).x))
                test.check(at.join() === "0,40,20", "the lists' text starts at 0, 40 and 20 px: " + at)
                const right = page.probe("right")
                test.check(Math.abs(right.x + right.width - 300) < 1, "a right-to-left list without padding ends at its edge: " + (right.x + right.width))
                const images = page.ops().filter(o => o.op === "image").map(o => Math.round(o.width))
                test.check(images.join() === Array(10).fill(10).join() + ",10,600", "ten tiles, one image, one stretched: " + images)
            } }
        ]
    }
}
