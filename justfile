default: bootstrap

bootstrap: ekhos

ekhos:
  cd ekhos && zig build && zig-out/bin/ekhos-render

test:
  cd ekhos && zig build

[script("nu")]
clear-exo:
  mut endpoint = '/api/session?archived=true&search=Exoskeleton'
  mut sessions = []
  loop {
    let page = (opencode api get $endpoint | from json)
    $sessions = ($sessions | append ($page.data | where title == 'Exoskeleton' | get id))
    let next = $page.cursor.next
    if $next == null { break }
    $endpoint = $"/api/session?cursor=($next | url encode)"
  }
  for session in $sessions {
    opencode session delete $session
  }
