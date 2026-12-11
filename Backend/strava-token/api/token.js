import { exchange } from "../lib/exchange.js";

export function POST(request) {
  return exchange(request, "authorization_code");
}

export function GET(request) {
  return exchange(request, "authorization_code");
}
