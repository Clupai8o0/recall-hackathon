import { GoogleGenerativeAI } from "@google/generative-ai";
import { NextRequest, NextResponse } from "next/server";

export async function POST(req: NextRequest) {
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    return NextResponse.json(
      { error: "GEMINI_API_KEY not configured" },
      { status: 500 }
    );
  }

  const { messages, model = "gemini-2.5-flash-lite" } = await req.json();
  const genAI = new GoogleGenerativeAI(apiKey);
  const chatModel = genAI.getGenerativeModel({ model });

  const history = (messages ?? []).slice(0, -1).map(
    (m: { role: string; content: string }) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    })
  );

  const last = messages?.[messages.length - 1]?.content ?? "";
  const chat = chatModel.startChat({ history });
  const result = await chat.sendMessage(last);
  const text = result.response.text();

  return NextResponse.json({ content: text });
}
