import Foundation

func fuzzJSONExtractor(seed: UInt64, iterations: Int) -> Int {
    let totalIterations = max(iterations, 1)
    let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, totalIterations))
    let chunkSize = (totalIterations + workers - 1) / workers
    let accumulator = FuzzAccumulator()
    let atoms = ["text", "\"", "\\", "{", "}", "[", "]", "\n", "\0", "é", "😀", "```"]

    DispatchQueue.concurrentPerform(iterations: workers) { worker in
        let start = worker * chunkSize
        let end = min(start + chunkSize, totalIterations)
        guard start < end else { return }

        var generator = Generator(state: worker == 0 ? seed : (seed ^ (UInt64(worker) &* 0x9e3779b97f4a7c15)))
        var failedChecks = 0
        var localFailures: Set<String> = []
        var cases = 0

        func check(_ condition: Bool, _ property: String, input: String) {
            guard !condition else { return }
            failedChecks += 1
            if localFailures.insert(property).inserted {
                accumulator.recordFailure(property: property) {
                    "FAIL JSON extractor \(property) case=\(cases) input=\(String(reflecting: input))"
                }
            }
        }

        for _ in start..<end {
            var content = ""
            for _ in 0..<generator.next(40) { content += atoms[generator.next(atoms.count)] }
            let json = String(data: try! JSONSerialization.data(withJSONObject: ["content": content, "number": generator.next(1000)], options: [.sortedKeys]), encoding: .utf8)!
            let wrapped = "preface\n" + json + "\nend"
            cases += 1
            check(LLMJSONExtractor.objectCandidates(in: wrapped) == [json], "quoted delimiters do not split objects", input: wrapped)
            check(LLMJSONExtractor.lastObject(in: wrapped + "\n{}") == "{}", "last object wins", input: wrapped)
            let array = "[\(json)]"
            check(LLMJSONExtractor.firstArray(in: "preface\n\(array)\n[]") == array, "first array retains nested strings", input: array)
        }

        accumulator.add(cases: cases, failedChecks: failedChecks)
    }

    print("JSON extractor seed=\(seed) cases=\(accumulator.cases) failedChecks=\(accumulator.failedChecks) propertiesFailed=\(accumulator.failures.count)")
    return accumulator.failedChecks
}
