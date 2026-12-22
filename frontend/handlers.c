#include <string.h>

#include "lvgl.h"
#include "ui_lvgl.h"

static void renderer_apply_theme(ui_theme_id_t id, const char *name)
{
    ui_set_theme(id);
    lv_subject_set_int(ui_get_subject_active_theme(), (int32_t)id);
    lv_subject_set_string(ui_get_subject_theme_name(), name);
}

static int renderer_handler_is(char *handler, const char *name)
{
    return handler != NULL && strcmp(handler, name) == 0;
}

void renderer_dispatch(char *handler, lv_event_t *e)
{
    (void)e;
    if(renderer_handler_is(handler, "select_catppuccin_mocha")) {
        renderer_apply_theme(UI_THEME_CATPPUCCIN_MOCHA, "Catppuccin Mocha");
    }
    else if(renderer_handler_is(handler, "select_catppuccin_latte")) {
        renderer_apply_theme(UI_THEME_CATPPUCCIN_LATTE, "Catppuccin Latte");
    }
    else if(renderer_handler_is(handler, "select_nord")) {
        renderer_apply_theme(UI_THEME_NORD, "Nord");
    }
    else if(renderer_handler_is(handler, "select_dracula")) {
        renderer_apply_theme(UI_THEME_DRACULA, "Dracula");
    }
    else if(renderer_handler_is(handler, "select_tokyo_night")) {
        renderer_apply_theme(UI_THEME_TOKYO_NIGHT, "Tokyo Night");
    }
    else if(renderer_handler_is(handler, "select_gruvbox")) {
        renderer_apply_theme(UI_THEME_GRUVBOX, "Gruvbox Dark");
    }
    else if(renderer_handler_is(handler, "select_solarized_light")) {
        renderer_apply_theme(UI_THEME_SOLARIZED_LIGHT, "Solarized Light");
    }
    else if(renderer_handler_is(handler, "select_rose_pine")) {
        renderer_apply_theme(UI_THEME_ROSE_PINE, "Rosé Pine");
    }
}
