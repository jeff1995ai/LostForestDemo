//
//  ContentView.swift
//  LostForestDemo
//
//  Created by Jeff Gajewski on 9/8/25.
//
import SwiftUI

struct ContentView: View {
    @State private var treeCount: Int = 0
    @State private var currentMessage: String? = nil
    @State private var messageOpacity: Double = 0
    
    var body: some View {
        ZStack {
            VStack {
                // Simple counter display for testing
                Text("Trees planted: \(treeCount)/14 - Tap to plant!")
                    .padding()
                    .background(Color.black.opacity(0.7))
                    .foregroundColor(.white)
                    .cornerRadius(8)
                    .padding(.top)
                
                ForestSceneView(streakCount: $treeCount, currentMessage: $currentMessage)
                    .ignoresSafeArea(.container, edges: .bottom)
            }
            
            // Encouraging message overlay
            if let message = currentMessage {
                VStack {
                    Spacer()
                    Text(message)
                        .font(.title2)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.vertical, 16)
                        .background(Color.black.opacity(0.75))
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .opacity(messageOpacity)
                        .animation(.easeInOut(duration: 0.5), value: messageOpacity)
                    Spacer()
                        .frame(height: 120) // Position above bottom edge
                }
                .allowsHitTesting(false) // Don't block taps
            }
        }
        .onChange(of: currentMessage) { _, newMessage in
            if newMessage != nil {
                // Fade in message
                withAnimation(.easeInOut(duration: 0.5)) {
                    messageOpacity = 1.0
                }
                // Auto fade out after 2.5 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    withAnimation(.easeInOut(duration: 0.5)) {
                        messageOpacity = 0.0
                    }
                }
            } else {
                // Message cleared, fade out immediately
                withAnimation(.easeInOut(duration: 0.5)) {
                    messageOpacity = 0.0
                }
            }
        }
    }
}
