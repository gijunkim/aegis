import Foundation
import MayhemHistoryEvaluation

@main enum MayhemHistoryEval {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count == 8 else {
            print("Usage: MayhemHistoryEval --dataset normalized.json --sources sources.json --json results.json --markdown report.md")
            return
        }
        var options: [String: String] = [:]
        for i in stride(from: 0, to: args.count, by: 2) {
            guard ["--dataset", "--sources", "--json", "--markdown"].contains(args[i]), options[args[i]] == nil else {
                throw NSError(domain: "MayhemHistoryEval", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid or duplicate argument"])
            }
            options[args[i]] = args[i + 1]
        }
        guard let dataset = options["--dataset"], let sources = options["--sources"],
              let json = options["--json"], let markdown = options["--markdown"] else { return }
        try MayhemHistoryEvaluator.run(datasetURL: URL(fileURLWithPath: dataset), sourcesURL: URL(fileURLWithPath: sources),
            jsonURL: URL(fileURLWithPath: json), markdownURL: URL(fileURLWithPath: markdown))
        print("Wrote offline history evaluation: \(json) and \(markdown)")
    }
}
