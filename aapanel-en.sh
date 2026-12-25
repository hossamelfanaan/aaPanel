#! /bin/bash
# By Hossam Elfanaan
# https://github.com/hossamelfanaan

# Colors
red(){
    echo -e "\033[31m\033[01m$1\033[0m"
}
green(){
    echo -e "\033[32m\033[01m$1\033[0m"
}
yellow(){
    echo -e "\033[33m\033[01m$1\033[0m"
}
blue(){
    echo -e "\033[34m\033[01m$1\033[0m"
}
purple(){
    echo -e "\033[35m\033[01m$1\033[0m"
}

# Install aaPanel
function aapanel-install(){
    wget -O "/root/aapanel-install.sh" "http://www.aapanel.com/script/install_6.0_en.sh"
    red "Installing the original aapanel panel from the official website."
    bash "/root/aapanel-install.sh"
}

# Install BTPanel
function bt-install(){  
    wget -O "/root/bt-install.sh" "http://download.bt.cn/install/install_6.0.sh"
    red "The original BTPanel is being installed from the official website.."
    bash "/root/bt-install.sh"
}

# Hossam Account
function hossam-account(){
    red "Please manually open the software store once before executing"
    sed -i 's|"endtime": -1|"endtime": 999999999999|g' /www/server/panel/data/plugin.json
    sed -i 's|"pro": -1|"pro": 0|g' /www/server/panel/data/plugin.json
    chattr +i /www/server/panel/data/plugin.json
    chattr -i /www/server/panel/data/repair.json
    rm /www/server/panel/data/repair.json
    cd /www/server/panel/data
    wget https://raw.githubusercontent.com/hossamelfanaan/aapanel/main/resource/repair.json
    chattr +i /www/server/panel/data/repair.json
    red "Hossam Account activated successfully."
}

# Clean up junk files
function clean-up-trash(){
    rm aapanel-install.sh bt-install.sh bt-uninstall.sh panel/ -rf
    red "Cleaned up successfully."
    red "If you want to remove this script, run "rm aapanel.sh -rf""
}

# Uninstall the panel
function uninstall(){
    wget -O "/root/bt-uninstall.sh" "http://download.bt.cn/install/bt-uninstall.sh"
    bash "/root/bt-uninstall.sh"
    red "Panel uninstalled successfully."
}

# Delete log files and lock the file to prevent writes
function log(){
    echo "" > /www/server/panel/script/site_task.py
    chattr +i /www/server/panel/script/site_task.py
    rm -rf /www/server/panel/logs/request/*
    chattr +i -R /www/server/panel/logs/request
}

# Menu
function start_menu(){
    clear
    purple " Thank you for using the aaPanel tool."
    purple " https://github.com/hossamelfanaan"
    yellow " ————————————————————————————————————————————————"
    green " 1. Install aaPanel on CentOS/Debian/Ubuntu"
    green " 2. Install BTPanel on CentOS/Debian/Ubuntu"
    yellow " ————————————————————————————————————————————————"
    green " 3. Hossam Account"
    green " 4. Delete log files, lock file write permissions"
    yellow " ————————————————————————————————————————————————"
    green " 5. Uninstall the aaPanel panel"
    green " 6. Cleanup script produces junk files"
    green " 0. Exit"

    echo
    read -p "Please key in numbers:" menuNumberInput
    case "$menuNumberInput" in
        1 )
           aapanel-install
	    ;;
        2 )
           bt-install
        ;;
        3 )
           hossam-account
        ;;
        4 )
           log
        ;;
        5 )
           uninstall
        ;;
        6 )
           clean-up-trash
        ;;
        0 )
            exit 1
        ;;
        * )
            clear
            red "Please enter the correct number!"
            start_menu
        ;;
    esac
}
start_menu "first"
