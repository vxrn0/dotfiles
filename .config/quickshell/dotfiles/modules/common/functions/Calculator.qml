pragma Singleton
import Quickshell

/**
 * Small arithmetic evaluator for the launcher. No eval(): a recursive descent
 * parser over + - * / % ^, parentheses, a few functions and constants.
 * Returns the formatted result, or "" when the query is not an expression.
 */
Singleton {
    id: root

    readonly property var constants: ({ pi: Math.PI, e: Math.E })
    readonly property var functions: ({
        sqrt: Math.sqrt, abs: Math.abs, round: Math.round, floor: Math.floor, ceil: Math.ceil,
        sin: Math.sin, cos: Math.cos, tan: Math.tan, log: Math.log10, ln: Math.log
    })

    function tokenize(expr) {
        const re = /^\s*(?:(\d+\.?\d*(?:e[+-]?\d+)?|\.\d+)|([a-z]+)|([-+*/%^()]))/;
        const tokens = [];
        let rest = expr;
        while (rest.trim().length > 0) {
            const m = re.exec(rest);
            if (!m) return null;
            if (m[1] !== undefined) tokens.push({ t: "num", v: parseFloat(m[1]) });
            else if (m[2] !== undefined) tokens.push({ t: "id", v: m[2] });
            else tokens.push({ t: "op", v: m[3] });
            rest = rest.slice(m[0].length);
        }
        return tokens;
    }

    function evaluate(query) {
        const expr = (query ?? "").trim().replace(/^=\s*/, "").toLowerCase();
        // Needs an operator or a function call; a bare number or word is not a calculation.
        if (!/[-+*/%^(]/.test(expr) || !/\d|pi|\be\b/.test(expr)) return "";
        const tokens = tokenize(expr);
        if (!tokens || tokens.length < 2) return "";

        let pos = 0;
        const peek = () => tokens[pos];
        const isOp = (v) => peek()?.t === "op" && peek().v === v;

        function primary() {
            const tok = tokens[pos++];
            if (!tok) throw 0;
            if (tok.t === "num") return tok.v;
            if (tok.t === "op" && tok.v === "(") {
                const v = sum();
                if (!isOp(")")) throw 0;
                pos++;
                return v;
            }
            if (tok.t === "id") {
                if (tok.v in root.functions && isOp("(")) return root.functions[tok.v](primary());
                if (tok.v in root.constants) return root.constants[tok.v];
            }
            throw 0;
        }
        function unary() {
            if (isOp("-")) { pos++; return -unary(); }
            if (isOp("+")) { pos++; return unary(); }
            return primary();
        }
        function power() {
            const base = unary();
            if (isOp("^")) { pos++; return Math.pow(base, power()); }
            return base;
        }
        function product() {
            let v = power();
            while (isOp("*") || isOp("/") || isOp("%")) {
                const op = tokens[pos++].v;
                const r = power();
                v = op === "*" ? v * r : op === "/" ? v / r : v % r;
            }
            return v;
        }
        function sum() {
            let v = product();
            while (isOp("+") || isOp("-")) {
                const op = tokens[pos++].v;
                const r = product();
                v = op === "+" ? v + r : v - r;
            }
            return v;
        }

        try {
            const v = sum();
            if (pos !== tokens.length || !isFinite(v)) return "";
            return String(Number(v.toPrecision(12)));
        } catch (e) {
            return "";
        }
    }
}
