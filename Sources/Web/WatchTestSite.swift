import Foundation
import NexusCore

/// `-NexusTestWatch`, with `-NexusTestBrowser` (UITests/WatchingTests): a made-up show site that plays the usual tricks, served as
/// Nexus's own words, never from the web (the laptop's desktop/tests/watch.mjs has the same one). Any tap on a page asks for an
/// advert in a new window; its player is a stand-in of 24 minutes that starts, stops and ends when told.
enum WatchTestSite {
    static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestWatch")

    /// part way through episode 3; and a film
    static let shows: [Watching.Show] = [
        .init(show: "Sky Harbour Season 2", url: "https://shows.test/watch/sky-harbour-2/episode-3/", site: "shows.test", episode: 3, season: 2, next: "https://shows.test/watch/sky-harbour-2/episode-4/", t: 760, d: 1440, seen: [1, 2], at: 9),
        .init(show: "The Long Rain", url: "https://films.test/the-long-rain", site: "films.test", t: 3725, d: 6000, at: 5),
    ]

    static func page(_ url: URL) -> String? {
        guard on, url.host == "shows.test", let n = url.path.split(separator: "-").last.flatMap({ Int($0.filter(\.isNumber)) }) else { return nil }
        let link = { (k: Int) in "/watch/sky-harbour-2/episode-\(k)/" }
        return """
        <!doctype html><html><head><title>Watch Sky Harbour Season 2 Episode \(n) Sub - Shows</title><meta name=viewport content="width=device-width">
        <style>body{margin:0;font:18px -apple-system;background:#f4f1ea;color:#222}#player{position:relative;width:100%;height:300px;background:#16323f}video{width:100%;height:100%}
        nav,main{padding:14px;display:flex;gap:16px;flex-wrap:wrap}button{font:inherit;padding:8px 12px}</style></head><body>
        <nav><b>Shows</b> <span>Home</span> <span>New</span></nav>
        <div id=player><video id=v playsinline></video></div>
        <main><button id=server onclick="this.textContent='Server 2 on'">Server 2</button><button id=end onclick="ending()">To the end</button>
        <button onclick="setTimeout(function(){location.href='https://moved.test/away'},50)">Leave the show</button>
        <a href="\(link(n - 1))">Before</a><a href="\(link(n + 1))">After</a><p>Episode \(n) of the made-up show</p></main>
        <script>
        var v=document.getElementById('v'),t=0,p=true,e=false;
        function tell(k){v.dispatchEvent(new Event(k))}
        Object.defineProperties(v,{duration:{get:function(){return 1440}},currentTime:{get:function(){return t},set:function(x){t=x;tell('seeked')}},paused:{get:function(){return p}},ended:{get:function(){return e}}});
        v.play=function(){p=false;tell('play');return Promise.resolve()};v.pause=function(){p=true;tell('pause')};
        function ending(){t=1440;e=true;p=true;tell('ended')}
        setTimeout(function(){tell('durationchange')},300);
        document.addEventListener('click',function(){var w=window.open('https://ads.test/win');w.location='https://ads.test/two';w.focus()});
        </script></body></html>
        """
    }
}
