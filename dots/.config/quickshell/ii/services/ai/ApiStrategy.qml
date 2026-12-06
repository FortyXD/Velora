import QtQuick

// Contract implemented by each chat provider. Request construction and streaming response parsing
// must agree on the provider's wire format.
QtObject {
    function buildEndpoint(model: AiModel): string {
        throw new Error("The chat provider must implement ApiStrategy.buildEndpoint");
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        throw new Error("The chat provider must implement ApiStrategy.buildRequestData");
    }

    function buildAuthorizationHeader(apiKeyEnvVarName: string): string {
        throw new Error("The chat provider must implement ApiStrategy.buildAuthorizationHeader");
    }

    function parseResponseLine(line: string, message: AiMessageData) {
        throw new Error("The chat provider must implement ApiStrategy.parseResponseLine");
    }

    // Providers with buffered responses or extra request setup override these hooks.
    function onRequestFinished(message: AiMessageData): var { return {}; }
    function reset() {}
    function buildScriptFileSetup(filePath) { return ""; }
    function finalizeScriptContent(scriptContent: string): string { return scriptContent; }
}
