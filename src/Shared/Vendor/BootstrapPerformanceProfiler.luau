--[[
    BootstrapPerformanceProfiler (Shared)
    =====================================
    Author: xsunnygal (3693744006)
    Updated: 26/08/10

    Samples server frame pacing and memory while bootstrap and deferred world
    generation load systems. Lifecycle integrations also record the duration
    and memory delta of each require/hook so sustained FPS loss can be tied to
    the system which had just loaded.
]]

const RunService = game:GetService("RunService")
const Stats = game:GetService("Stats")
const Workspace = game:GetService("Workspace")

const SAMPLE_INTERVAL_SECONDS = 1
const SLOW_FRAME_SECONDS = 0.05
const SEVERE_FRAME_SECONDS = 0.1
const MAX_LABELS_PER_WINDOW = 6
const SUMMARY_SYSTEM_COUNT = 15
const ACTIVITY_REPORT_INTERVAL_SECONDS = 5
const ACTIVITY_REPORT_COUNT = 12

type RProfileEvent = {
	label: string,
	durationMilliseconds: number,
	memoryDeltaMb: number,
	succeeded: boolean,
}

type RWindowSample = {
	fps: number,
	p95Milliseconds: number,
	worstMilliseconds: number,
	memoryMb: number,
	labels: string,
}

type RActivity = {
	callCount: number,
	totalSeconds: number,
	maximumSeconds: number,
}

type RGauge = {
	value: number,
	lastReportedValue: number?,
}

type RMemoryCategory = {
	name: string,
	value: number,
}

local BootstrapPerformanceProfiler = {}

local isActive = false
local sessionId = 0
local startedAt = 0
local initialMemoryMb = 0
local peakMemoryMb = 0
local windowStartedAt = 0
local windowFrameTimes: { number } = {}
local windowLabels: { string } = {}
local windowLabelLookup: { [string]: boolean } = {}
local profileEvents: { RProfileEvent } = {}
local windowSamples: { RWindowSample } = {}
local activityByLabel: { [string]: RActivity } = {}
local gaugesByLabel: { [string]: RGauge } = {}
local previousMemoryByCategory: { [string]: number } = {}
local activityWindowStartedAt = 0
local sampleCount = 0
local totalSlowFrames = 0
local totalSevereFrames = 0
local worstWindowFps = math.huge
local worstWindowP95Milliseconds = 0
local worstFrameMilliseconds = 0
local heartbeatConnection: RBXScriptConnection? = nil
local latestLabel = "profiler started"
local latestLabelAt = 0

local function memoryUsageMb(): number
	return Stats:GetTotalMemoryUsageMb()
end

local function printMemoryCategorySummary()
	const categories = {} :: { RMemoryCategory }
	for _, tag in Enum.DeveloperMemoryTag:GetEnumItems() do
		const ok, value = pcall(Stats.GetMemoryUsageMbForTag, Stats, tag)
		if ok and type(value) == "number" then
			table.insert(categories, {
				name = tag.Name,
				value = value,
			})
		end
	end
	table.sort(categories, function(left, right): boolean
		return left.value > right.value
	end)

	const categoryTexts = {}
	for index = 1, math.min(#categories, 8) do
		const category = categories[index]
		const previousValue = previousMemoryByCategory[category.name]
		const delta = if previousValue ~= nil then category.value - previousValue else 0
		table.insert(
			categoryTexts,
			`{category.name} {string.format("%.1f", category.value)}MB ({string.format("%+.1f", delta)})`
		)
	end

	for _, category in categories do
		previousMemoryByCategory[category.name] = category.value
	end
	print(`[BootPerf:Memory] {table.concat(categoryTexts, " | ")}`)
end

local function printActivitySummary()
	const now = os.clock()
	const elapsedSeconds = math.max(now - activityWindowStartedAt, 0.001)
	const ordered: { { label: string, activity: RActivity } } = {}
	for label, activity in activityByLabel do
		table.insert(ordered, { label = label, activity = activity })
	end
	table.sort(ordered, function(left, right): boolean
		return left.activity.totalSeconds > right.activity.totalSeconds
	end)

	if #ordered == 0 then
		print(`[BootPerf:Activity {string.format("%.1f", elapsedSeconds)}s] no instrumented runtime callbacks ran`)
	else
		print(`[BootPerf:Activity {string.format("%.1f", elapsedSeconds)}s] top instrumented runtime CPU`)
		for index = 1, math.min(#ordered, ACTIVITY_REPORT_COUNT) do
			const entry = ordered[index]
			const activity = entry.activity
			const averageMilliseconds = activity.totalSeconds * 1000 / activity.callCount
			print(
				`[BootPerf:Activity #{index}] {entry.label} | {string.format("%.1f", activity.callCount / elapsedSeconds)}/s | CPU {string.format("%.1f", activity.totalSeconds * 1000)}ms ({string.format("%.1f", activity.totalSeconds / elapsedSeconds * 100)}%) | avg/max {string.format("%.3f", averageMilliseconds)}/{string.format("%.3f", activity.maximumSeconds * 1000)}ms`
			)
		end
	end

	const orderedGaugeLabels = {}
	for label in gaugesByLabel do
		table.insert(orderedGaugeLabels, label)
	end
	table.sort(orderedGaugeLabels)
	for _, label in orderedGaugeLabels do
		const gauge = gaugesByLabel[label]
		const delta = if gauge.lastReportedValue ~= nil then gauge.value - gauge.lastReportedValue else 0
		print(
			`[BootPerf:Gauge] {label} | current {string.format("%.0f", gauge.value)} | delta {string.format("%+.0f", delta)}`
		)
		gauge.lastReportedValue = gauge.value
	end
	printMemoryCategorySummary()

	table.clear(activityByLabel)
	activityWindowStartedAt = now
end

local function stopProfiler()
	if not isActive then
		return
	end

	isActive = false
	if heartbeatConnection then
		heartbeatConnection:Disconnect()
		heartbeatConnection = nil
	end
	if next(activityByLabel) ~= nil then
		printActivitySummary()
	end

	table.sort(profileEvents, function(left: RProfileEvent, right: RProfileEvent): boolean
		return left.durationMilliseconds > right.durationMilliseconds
	end)

	const elapsedSeconds = os.clock() - startedAt
	const finalMemoryMb = memoryUsageMb()
	const reportedWorstFps = if worstWindowFps == math.huge then 0 else worstWindowFps
	print(
		`[BootPerf:Summary] sampled {sampleCount} windows over {string.format("%.1f", elapsedSeconds)}s | worst FPS {string.format("%.1f", reportedWorstFps)} | worst p95 {string.format("%.1f", worstWindowP95Milliseconds)}ms | worst frame {string.format("%.1f", worstFrameMilliseconds)}ms | >50ms {totalSlowFrames} | >100ms {totalSevereFrames} | memory {string.format("%.1f", initialMemoryMb)} -> {string.format("%.1f", finalMemoryMb)} MB | peak {string.format("%.1f", peakMemoryMb)} MB`
	)

	const eventCount = math.min(#profileEvents, SUMMARY_SYSTEM_COUNT)
	for index = 1, eventCount do
		const event = profileEvents[index]
		const result = if event.succeeded then "OK" else "FAILED"
		print(
			`[BootPerf:Slowest #{index}] {result} {event.label} | {string.format("%.1f", event.durationMilliseconds)}ms | memory {string.format("%+.2f", event.memoryDeltaMb)} MB`
		)
	end

	table.sort(windowSamples, function(left: RWindowSample, right: RWindowSample): boolean
		return left.fps < right.fps
	end)
	for index = 1, math.min(#windowSamples, 5) do
		const sample = windowSamples[index]
		print(
			`[BootPerf:Lowest FPS #{index}] {string.format("%.1f", sample.fps)} FPS | p95/worst {string.format("%.1f", sample.p95Milliseconds)}/{string.format("%.1f", sample.worstMilliseconds)}ms | memory {string.format("%.1f", sample.memoryMb)} MB | {sample.labels}`
		)
	end
end

--[=[
	@server
	@tag Diagnostics
	@tag Cleanup

	start
	=====

	Starts one bounded Heartbeat sampler. Calling code should start this before
	loading runtime assets so the report captures the complete boot sequence.
	The profiler owns and disconnects its Heartbeat connection when duration
	expires.

	@param durationSeconds -- Positive duration covering bootstrap and deferred work.

	@error "AlreadyActive" -- Raised when a second profiling session is started.
]=]
function BootstrapPerformanceProfiler.start(durationSeconds: number)
	assert(RunService:IsServer(), "[BootstrapPerformanceProfiler] start is server-only")
	assert(not isActive, "[BootstrapPerformanceProfiler] a profiling session is already active")
	assert(durationSeconds > 0, "[BootstrapPerformanceProfiler] durationSeconds must be positive")

	isActive = true
	sessionId += 1
	const currentSessionId = sessionId
	startedAt = os.clock()
	windowStartedAt = startedAt
	initialMemoryMb = memoryUsageMb()
	peakMemoryMb = initialMemoryMb
	windowFrameTimes = {}
	windowLabels = {}
	windowLabelLookup = {}
	profileEvents = {}
	windowSamples = {}
	activityByLabel = {}
	gaugesByLabel = {}
	previousMemoryByCategory = {}
	activityWindowStartedAt = startedAt
	sampleCount = 0
	totalSlowFrames = 0
	totalSevereFrames = 0
	worstWindowFps = math.huge
	worstWindowP95Milliseconds = 0
	worstFrameMilliseconds = 0
	latestLabel = "profiler started"
	latestLabelAt = startedAt

	print(`[BootPerf] profiling server load for {string.format("%.1f", durationSeconds)}s`)

	heartbeatConnection = RunService.Heartbeat:Connect(function(dt: number)
		if not isActive then
			return
		end

		table.insert(windowFrameTimes, dt)
		const now = os.clock()
		const elapsed = now - windowStartedAt
		if elapsed < SAMPLE_INTERVAL_SECONDS then
			return
		end

		table.sort(windowFrameTimes)
		const frameCount = #windowFrameTimes
		const fps = frameCount / elapsed
		local averageFrameSeconds = 0
		local slowFrames = 0
		local severeFrames = 0
		for _, frameTime in windowFrameTimes do
			averageFrameSeconds += frameTime
			if frameTime >= SLOW_FRAME_SECONDS then
				slowFrames += 1
			end
			if frameTime >= SEVERE_FRAME_SECONDS then
				severeFrames += 1
			end
		end
		averageFrameSeconds /= math.max(frameCount, 1)

		const percentileIndex = math.clamp(math.ceil(frameCount * 0.95), 1, math.max(frameCount, 1))
		const p95FrameSeconds = if frameCount > 0 then windowFrameTimes[percentileIndex] else 0
		const worstFrameSeconds = if frameCount > 0 then windowFrameTimes[frameCount] else 0
		const currentMemoryMb = memoryUsageMb()
		peakMemoryMb = math.max(peakMemoryMb, currentMemoryMb)
		worstWindowFps = math.min(worstWindowFps, fps)
		worstWindowP95Milliseconds = math.max(worstWindowP95Milliseconds, p95FrameSeconds * 1000)
		worstFrameMilliseconds = math.max(worstFrameMilliseconds, worstFrameSeconds * 1000)
		totalSlowFrames += slowFrames
		totalSevereFrames += severeFrames
		sampleCount += 1

		const displayedLabels: { string } = {}
		for index = 1, math.min(#windowLabels, MAX_LABELS_PER_WINDOW) do
			table.insert(displayedLabels, windowLabels[index])
		end
		local labelsText = if #displayedLabels > 0 then table.concat(displayedLabels, ", ") else "idle/post-load"
		if #windowLabels > MAX_LABELS_PER_WINDOW then
			labelsText ..= ` (+{#windowLabels - MAX_LABELS_PER_WINDOW} more)`
		end
		const recentLabelText = `latest {latestLabel} ({string.format("%.1f", now - latestLabelAt)}s ago)`
		table.insert(windowSamples, {
			fps = fps,
			p95Milliseconds = p95FrameSeconds * 1000,
			worstMilliseconds = worstFrameSeconds * 1000,
			memoryMb = currentMemoryMb,
			labels = `{labelsText}; {recentLabelText}`,
		})

		print(
			`[BootPerf:Window {sampleCount}] FPS {string.format("%.1f", fps)} | frame avg/p95/worst {string.format("%.1f", averageFrameSeconds * 1000)}/{string.format("%.1f", p95FrameSeconds * 1000)}/{string.format("%.1f", worstFrameSeconds * 1000)}ms | hitches >50/>100ms {slowFrames}/{severeFrames} | physics {string.format("%.1f", Workspace:GetRealPhysicsFPS())} | memory {string.format("%.1f", currentMemoryMb)} MB ({string.format("%+.1f", currentMemoryMb - initialMemoryMb)}) | Lua {string.format("%.1f", gcinfo() / 1024)} MB | loaded: {labelsText} | {recentLabelText}`
		)
		if now - activityWindowStartedAt >= ACTIVITY_REPORT_INTERVAL_SECONDS then
			printActivitySummary()
		end

		windowStartedAt = now
		windowFrameTimes = {}
		windowLabels = {}
		windowLabelLookup = {}
	end)

	task.delay(durationSeconds, function()
		if isActive and sessionId == currentSessionId then
			stopProfiler()
		end
	end)
end

--[=[
	@server
	@tag Diagnostics

	mark
	====

	Adds a loading phase to the current one-second FPS window and logs its exact
	start time. Repeated marks in one window are collapsed.
]=]
function BootstrapPerformanceProfiler.mark(label: string)
	if not isActive then
		return
	end

	if not windowLabelLookup[label] then
		windowLabelLookup[label] = true
		table.insert(windowLabels, label)
	end
	latestLabel = label
	latestLabelAt = os.clock()
	print(`[BootPerf:Phase +{string.format("%.2f", os.clock() - startedAt)}s] {label}`)
end

--[=[
	@server
	@tag Diagnostics

	logLifecycle
	============

	Prints an explicit lifecycle checkpoint while profiling is enabled. CommonsLib
	uses this for every loaded module, including modules without a given hook.
]=]
function BootstrapPerformanceProfiler.logLifecycle(moduleName: string, hookName: string, status: string)
	if not isActive then
		return
	end

	print(`[BootPerf:Lifecycle] {moduleName}.{hookName} {status}`)
end

--[=[
	@server
	@tag Diagnostics

	beginActivity
	=============

	Begins timing a recurring runtime callback and opens a matching MicroProfiler
	label. Returns a disabled sentinel when bootstrap profiling is off.
]=]
function BootstrapPerformanceProfiler.beginActivity(label: string): number
	if not isActive then
		return -1
	end

	debug.profilebegin(label)
	return os.clock()
end

--[=[
	@server
	@tag Diagnostics

	endActivity
	===========

	Closes a recurring callback sample and aggregates it for the next five-second
	activity ranking. This must run on the same thread as beginActivity.
]=]
function BootstrapPerformanceProfiler.endActivity(label: string, activityStartedAt: number)
	if activityStartedAt < 0 then
		return
	end

	const elapsedSeconds = os.clock() - activityStartedAt
	debug.profileend()
	if not isActive then
		return
	end

	local activity = activityByLabel[label]
	if not activity then
		activity = {
			callCount = 0,
			totalSeconds = 0,
			maximumSeconds = 0,
		}
		activityByLabel[label] = activity
	end
	activity.callCount += 1
	activity.totalSeconds += elapsedSeconds
	activity.maximumSeconds = math.max(activity.maximumSeconds, elapsedSeconds)
end

--[=[
	@server
	@tag Diagnostics

	setGauge
	========

	Records a current cardinality or monotonic counter for the recurring activity
	report. Reports include the current value and change since the previous window,
	which makes registration and task-backlog leaks visible over time.
]=]
function BootstrapPerformanceProfiler.setGauge(label: string, value: number)
	if not isActive then
		return
	end

	local gauge = gaugesByLabel[label]
	if not gauge then
		gauge = {
			value = value,
			lastReportedValue = nil,
		}
		gaugesByLabel[label] = gauge
		return
	end

	gauge.value = value
end

--[=[
	@server
	@tag Diagnostics

	record
	======

	Records a completed require or lifecycle hook. Pass values sampled directly
	before the operation so duration and total-memory growth remain attributable
	to that operation even when it yields.
]=]
function BootstrapPerformanceProfiler.record(
	label: string,
	operationStartedAt: number,
	memoryBeforeMb: number,
	succeeded: boolean
)
	if not isActive then
		return
	end

	const durationMilliseconds = (os.clock() - operationStartedAt) * 1000
	const memoryDeltaMb = memoryUsageMb() - memoryBeforeMb
	table.insert(profileEvents, {
		label = label,
		durationMilliseconds = durationMilliseconds,
		memoryDeltaMb = memoryDeltaMb,
		succeeded = succeeded,
	})
	if not windowLabelLookup[label] then
		windowLabelLookup[label] = true
		table.insert(windowLabels, label)
	end
	latestLabel = label
	latestLabelAt = os.clock()

	const result = if succeeded then "OK" else "FAILED"
	print(
		`[BootPerf:System] {result} {label} | {string.format("%.1f", durationMilliseconds)}ms | memory {string.format("%+.2f", memoryDeltaMb)} MB`
	)
end

--[=[
	@server
	@tag Diagnostics

	getMemoryUsageMb
	================

	Returns Roblox's current total memory reading for an operation's baseline.
]=]
function BootstrapPerformanceProfiler.getMemoryUsageMb(): number
	if not isActive then
		return 0
	end

	return memoryUsageMb()
end

return BootstrapPerformanceProfiler
