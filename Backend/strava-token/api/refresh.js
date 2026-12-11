import { exchange } from "../lib/exchange.js";

export function POST(request) {
  return exchange(request, "refresh_token");
}

export function GET(request) {
  return exchange(request, "refresh_token");
}
