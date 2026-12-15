local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

-- Last file of the library: later copies of the same version skip every file.
FUI.__building = nil
