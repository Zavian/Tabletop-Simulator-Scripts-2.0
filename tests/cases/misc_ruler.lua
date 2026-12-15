-- target: bc8867
-- Range ruler: each range option draws its circles; Clear removes them.

toggleVeryClose()
ok("Very Close draws one circle", #(self.getVectorLines() or {}) == 1, #(self.getVectorLines() or {}))
toggleFar()
ok("Far draws three circles", #(self.getVectorLines() or {}) == 3, #(self.getVectorLines() or {}))
drawCircles(nil)
self.setColorTint({1, 1, 1})
ok("Clear removes the circles", #(self.getVectorLines() or {}) == 0, #(self.getVectorLines() or {}))
