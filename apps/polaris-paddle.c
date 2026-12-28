/* Original silent SDL2 game for checking accelerated rendering and touch input. */
#include <SDL.h>
#include <stdio.h>

static float clamp(float value, float minimum, float maximum) {
    return value < minimum ? minimum : value > maximum ? maximum : value;
}

int main(void) {
    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS) != 0) {
        fprintf(stderr, "SDL init: %s\n", SDL_GetError());
        return 1;
    }
    SDL_Window *window = SDL_CreateWindow("Polaris Paddle - drag to move, Esc to quit",
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, 1280, 720, SDL_WINDOW_SHOWN);
    SDL_Renderer *renderer = window ? SDL_CreateRenderer(window, -1,
        SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC) : NULL;
    if (!renderer) {
        fprintf(stderr, "Accelerated renderer: %s\n", SDL_GetError());
        SDL_Quit();
        return 2;
    }
    SDL_RendererInfo info;
    SDL_GetRendererInfo(renderer, &info);
    printf("POLARIS_GAME renderer=%s accelerated=%d\n", info.name,
        !!(info.flags & SDL_RENDERER_ACCELERATED));
    fflush(stdout);
    SDL_RenderSetLogicalSize(renderer, 640, 360);
    float paddle = 275, x = 320, y = 130, vx = 150, vy = 130;
    unsigned score = 0;
    int running = 1;
    Uint64 previous = SDL_GetPerformanceCounter();
    while (running) {
        SDL_Event event;
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_QUIT || (event.type == SDL_KEYDOWN && event.key.keysym.sym == SDLK_ESCAPE)) running = 0;
            if (event.type == SDL_MOUSEMOTION || event.type == SDL_MOUSEBUTTONDOWN) {
                int position = event.type == SDL_MOUSEMOTION ? event.motion.x : event.button.x;
                paddle = clamp((float)position - 45, 0, 550);
            }
            if (event.type == SDL_FINGERDOWN || event.type == SDL_FINGERMOTION) {
                paddle = clamp(event.tfinger.x * 640 - 45, 0, 550);
            }
            if (event.type == SDL_KEYDOWN) {
                if (event.key.keysym.sym == SDLK_LEFT) paddle = clamp(paddle - 30, 0, 550);
                if (event.key.keysym.sym == SDLK_RIGHT) paddle = clamp(paddle + 30, 0, 550);
            }
        }
        Uint64 now = SDL_GetPerformanceCounter();
        float delta = (float)(now - previous) / (float)SDL_GetPerformanceFrequency();
        previous = now;
        if (delta > 0.04f) delta = 0.04f;
        x += vx * delta;
        y += vy * delta;
        if (x < 8 || x > 624) { x = clamp(x, 8, 624); vx = -vx; }
        if (y < 26) { y = 26; vy = -vy; }
        if (vy > 0 && y >= 316 && y < 337 && x + 8 >= paddle && x <= paddle + 90) {
            y = 315; vy = -vy; score++;
            vx = (x - paddle - 45) * 5;
        }
        if (y > 365) { x = 320; y = 100; vx = 150; vy = 130; score = 0; }
        SDL_SetRenderDrawColor(renderer, 10, 17, 32, 255);
        SDL_RenderClear(renderer);
        SDL_SetRenderDrawColor(renderer, 31, 49, 73, 255);
        for (int column = 0; column < 20; column++) {
            SDL_Rect tile = {column * 32 + 2, 5, 27, 8};
            SDL_RenderFillRect(renderer, &tile);
        }
        SDL_SetRenderDrawColor(renderer, 59, 214, 205, 255);
        for (unsigned i = 0; i < score % 21; i++) {
            SDL_Rect mark = {(int)i * 30 + 8, 5, 24, 8};
            SDL_RenderFillRect(renderer, &mark);
        }
        SDL_Rect bat = {(int)paddle, 325, 90, 10};
        SDL_RenderFillRect(renderer, &bat);
        SDL_SetRenderDrawColor(renderer, 249, 129, 160, 255);
        SDL_Rect ball = {(int)x, (int)y, 9, 9};
        SDL_RenderFillRect(renderer, &ball);
        SDL_RenderPresent(renderer);
    }
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
