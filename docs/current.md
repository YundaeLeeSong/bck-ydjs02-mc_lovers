here is what I did in the oci session

```sh


sudo apt update

########################################################################
sudo apt install ufw -y
# Firewall verification
sudo ufw status



# List all rules in the INPUT chain
sudo iptables -L INPUT -n -v --line-numbers
# Allow the default Bedrock UDP port
sudo iptables -I INPUT -p udp --dport 19132 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 25565 -j ACCEPT
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 80 -j ACCEPT # Hypertext Transfer Protocol (HTTP)
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 443 -j ACCEPT # HTTP over TLS/SSL (HTTPS).

# cat the IPv4 rules file to ensure your new ports appear there
cat /etc/iptables/rules.v4
# Save the rules so they persist after reboot
sudo apt install iptables-persistent -y
sudo netfilter-persistent save


# 1. Allow HTTP (Port 80) - Insert at position 5 (before the Reject rule)
sudo iptables -I INPUT 5 -p tcp --dport 80 -j ACCEPT
# 2. Allow HTTPS (Port 443) - Insert at position 5 (pushing previous one to 6, and Reject to 7)
sudo iptables -I INPUT 5 -p tcp --dport 443 -j ACCEPT

# 3. Save rules so they survive reboot
sudo netfilter-persistent save




# Certbot (https://, "Pedlock")
sudo apt update
sudo apt install certbot python3-certbot-nginx -y
sudo certbot --nginx -d ydjs-hub.me -d www.ydjs-hub.me # When prompted, choose "Redirect" to automatically send all http traffic to https.
sudo certbot renew --dry-run # Let's Encrypt certificates expire every 90 days, but on Ubuntu, Certbot automatically installs a "timer" that checks and renews them for you twice a day.

sudo nano /etc/nginx/sites-available/default  # nginx config
sudo nginx -t                                 # Test
sudo pkill -f nginx
sudo systemctl start nginx
sudo systemctl reload nginx                   # Reload

########################################################################


htop # to monitor hardware usages (including Swap File)






# Screen Session Management:
# - Create a new named session: screen -S <session-name>
# - Detach from session (keeps it running in background): Press Ctrl+A, then press D
#
# - List all screen sessions:       screen -ls
# - Attach back to a session:       screen -r mc
# - Kill a session (from outside):  screen -X -S mc quit

# - Attach to a detached session (force if attached elsewhere): screen -d -r mc
# - Switch between sessions: screen -r <session-name>
# - Kill a session (from within): Press Ctrl+A, then press K, then Y to confirm



# ##### HARD RESET
rm -rf mc-lovers* # removes binary distro and zip files only, not minecraft artifacts (mclover*)
# 1. Download your pre-built bundle from GitHub
wget https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz
# wget https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/download/v2.0.1/mc-lovers-ubuntu-arm64.tar.gz
# 2. Extract it
tar -xzvf mc-lovers-ubuntu-arm64.tar.gz



sudo apt install -y screen
screen -ls
# ##### SOFT RESET
# 3. Run it (No Java installation required!)
screen -X -S mc quit 2>/dev/null || true
screen -dmS mc ./mc-lovers/bin/mc-lovers
# - Detach from session (keeps it running in background): Press Ctrl+A, then press D

# check ports conditions
ss -tulnp | grep 25565
ss -tulnp | grep 19132

# - List all screen sessions:       screen -ls
# - Attach back to a session:       screen -r mc
# - Kill a session (from outside):  screen -X -S mc quit
```
