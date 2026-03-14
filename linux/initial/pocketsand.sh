#!/bin/bash -i

# tee output
{

echo "- checking dependencies"
dependencies=(iptables conntrack killall)
for i in ${dependencies[@]}; do
    if ! command -v $i &> /dev/null
    then
        echo -n "$i could not be found. Do you want to continue anyways? [Y/n]: " 
        read -r
        if [[ $REPLY =~ ^[Nn]$ ]]
        then
            echo "exiting"
            exit 1
        fi
    fi
done


mkdir /quarantine/

# LD_PRELOAD
echo "## LD_PRELOAD" 
export CHROOT=/etc
function copy_binary() {
    for i in $(ldd $* | grep -v dynamic | cut -d " " -f 3 | sed 's/://' | sort | uniq); do
        cp --parents $i $CHROOT
    done
        cp --parents /lib64/ld-linux-x86-64.so.2 $CHROOT
}
# setup directory layout
mkdir -p $CHROOT/{dev,etc,home,tmp,proc,root,var}
# copy programs and libraries
copy_binary /bin/{bash,cat}
if chroot /etc /bin/cat ld.so.preload > /dev/null 2> /dev/null
then
    echo "WARNRING LD.SO.PRELOAD HAS CONTENTS:"
    echo "$(chroot /etc /bin/cat ld.so.preload)"
    chroot /etc/ /bin/bash -c "echo > ld.so.preload"
else
    echo "ld.so.preload is empty :)"
fi

# generate report of findings
echo "# Pocketsand report" tee pocketLog.md
echo "### $(date)"
echo "## findings" 

# PATH
echo "- PATH: $PATH" 
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

# dotfiles (bashrc and profile)
echo "## - root dotfiles" 
echo "\`\`\`bash"
echo "### /root/.bashrc"
cat /root/.bashrc
echo "### /root/.profile"
cat /root/.profile
echo "### /etc/profile"
cat /etc/profile
echo "### /etc/bash.bashrc"
cat /etc/bash.bashrc
echo "\`\`\`"

# env
echo "- env" 
echo "\`\`\`bash" 
env 
echo "\`\`\`" 


#kernel paramaters
echo "- sysctl -a > /kernParams" 
sysctl -a > /kernParams 


# netstat -plunt
echo "- netstat plunt" 
echo "\`\`\`bash" 
netstat -plunt 
echo "\`\`\`" 

# netstat -punt
echo "- netstat punt" 
echo "\`\`\`bash" 
netstat -punt 
echo "\`\`\`" 

echo "- link vsock xdp"
echo "\`\`\`bash" 
for i in `echo link vsock xdp`
do
    echo "checking for family $i"
    ss -p -f $i | grep -oP 'pid=\K\d+' | sort -u | xargs -I {} ps -f -p {}
done
echo "\`\`\`" 

# ps -fux
echo "- ps fux" 
echo "\`\`\`bash" 
ps -fux 
echo "\`\`\`" 

# all crontabs
echo "## all crontabs" 
for user in $(cut -f1 -d: /etc/passwd); do 
    crontab_contents=$(crontab -u $user -l 2>/dev/null)
    RESULT=$?
    # echo "RESULT: $RESULT" 
    if [ $RESULT -eq 0 ]; then
        echo "- $user"  
        echo "\`\`\`bash" 
        echo "$crontab_contents" 
        echo "\`\`\`" 
    fi
done
# system crontab
echo "- system crontab"
echo "\`\`\`bash"
cat /etc/crontab
find /etc/cron.d /etc/cron.daily /etc/cron.hourly /etc/cron.weekly /etc/cron.monthly -type f -exec cat {} \;
echo "\`\`\`"

# anacrontab
echo "- anacrontab"
echo "\`\`\`bash"
cat /etc/anacrontab
echo "\`\`\`"

# check for past ansible tasks (likely redteam activity)
echo "## relevant /var/log/messages"
echo "\`\`\`bash"
cat /var/log/messages* | grep -i "ansible" | grep "command\|file\|get_url"



# Throw sand
echo "# Throwing sand" 

# if script over ssh
if [ -n "$SSH_CONNECTION" ] || [ `head -c 3 /sys/hypervisor/uuid` == ec2 ]; then
    echo "### script is running over ssh. SSH will not be disabled or firewall blocked." 
    IS_RUNNING_OVER_SSH=true
else
    IS_RUNNING_OVER_SSH=false
fi








# dns
echo "## dns" 
echo "- old dns" 
echo "\`\`\`bash" 
cat /etc/resolv.conf 
echo "\`\`\`" 
cp /etc/resolv.conf /quarantine/resolv.conf.bak
echo "- nameserver 1.1.1.1 > /etc/resolv.conf" 
echo "nameserver 1.1.1.1" > /etc/resolv.conf 

#ldap
echo "## disabling ldap" 
echo "- sed -i 's/ldap/db files/g' /etc/nsswitch.conf" 
sed -i 's/ldap/db files/g' /etc/nsswitch.conf 

# sudo
echo "## nuking sudo" 
echo '- mv /etc/sudoers /quarantine/etc/sudoers.bak' 
mv /etc/sudoers /quarantine/etc/sudoers.bak
echo "- echo > /etc/sudoers" 
echo > /etc/sudoers 

# ssh keys
echo "## nuking ssh keys" 
echo "\`\`\`bash" 
echo 'for i in $(getent passwd | cut -d: -f6); do' 
echo 'mv $i/.ssh/ /quarantine/ssh_keys/$i 2>/dev/null;' 
echo 'done' 
echo "\`\`\`" 
mkdir /quarantine/ssh_keys
for i in $(getent passwd | cut -d: -f6); do 
mv $i/.ssh/ /quarantine/ssh_keys/$i 2>/dev/null;
done 

# password
echo "## setting root password to P@ssw0rd" 
echo '- echo "root:P@ssw0rd" | chpasswd' 
echo "root:P@ssw0rd" | chpasswd 

# dotfiles
echo "## nuking dotfiles" 
mv /etc/bash.bashrc /quarantine/etc/bash.bashrc.bak
mv /etc/profile /quarantine/etc/profile.bak
mv /root/.bashrc /quarantine/root/.bashrc.bak
mv /root/.profile /quarantine/root/.profile.bak
echo 'export PS1="\[$(tput setaf 216)\]\u\[$(tput setaf 220)\]@\[$(tput setaf 222)\]\h \[$(tput setaf 229)\]\w \[$(tput sgr0)\]$ "' > ~/.bashrc
echo "export PATH='$PATH'" >> ~/.bashrc

# crontabs
echo "## nuking crontabs" 
echo "\`\`\`bash" 
echo 'for i in $(getent passwd | cut -d: -f1); do crontab -u $i -r; done' 
echo "\`\`\`" 
for i in $(getent passwd | cut -d: -f1); do crontab -u $i -r; done 
cp /etc/crontab /quarantine/etc/crontab.bak
echo > /etc/crontab

# anacrontab
echo "## nuking anacrontab"
cp /etc/anacrontab /quarantine/etc/anacrontab.bak
echo > /etc/anacrontab


# stopping scheduled tasks
echo "## stopping scheduled tasks" 
echo "\`\`\`bash" 
echo "service cron stop" 
echo "service crond stop" 
echo "service atd stop" 
echo "\`\`\`" 
service cron stop 2>&1 
service crond stop 2>&1 
service atd stop 2>&1 


# killall
echo "## killall" 
echo "- \`killall sh dash zsh ksh tcsh fish python python3 php php5 php8 php7 perl\`" 
killall sh dash zsh ksh tcsh fish python python3 php php5 php8 php7 perl 

# if not IS_RUNNING_OVER_SSH, kill ssh
if [ "$IS_RUNNING_OVER_SSH" = false ]; then
    echo "- \`killall ssh\`" 
    killall ssh 
fi




# kill sql based webshells
# Check if SQL is even installed, if its not this is useless
if [[ -d "/var/lib/mysql" ]]; then
    # Get the root password for the database

    # Declare an array of reasonable passwords; first field is intentionally blank for no password
    # Use set to disable history expansion to allow us to properly use ! as trying to escape in this case leads to SQL seeing the password as invalid
    set +H
    declare -a passwords=("" "-pchangeme" "-p!Password123" "-pchangemenow" "-p!Changeme123" "-pP@ssw0rd")
    set -H

    # For loop over possible passwords
    for password in "${passwords[@]}"
    do

        # Attempt to run a command with this password
        mysql -u root $password -e "SHOW DATABASES;" &> /dev/null
        
        # Check if the previous query failed
        if [[ $? = 0 ]]; then

            # Exit the loop with password variable correctly set
            break
            
        fi
    done

    # Query MySQL for the plugin_dir value and assign it to a Bash variable
    plugin_dir=$(mysql -u root $password -sse "SELECT @@plugin_dir")

    echo "MySQL plugin dir is $plugin_dir. Look for files with weird modification dates. Contents include the following:"
    echo
    ls -l $plugin_dir
    
    echo; echo

    echo "If UDFs exist it is likely very bad. The third column (dl) is the filename in the plugin dir (above) being loaded. The MySQL UDFs are the following:"
    echo
    mysql -u root $password -e "select * from mysql.func;"
    # if response is not empty, then we have UDFs
    if [[ $(mysql -u root $password -sse "select * from mysql.func;") ]]; then
        echo "UDFs exist. This is likely very bad. Would you like to quarantine them? [Y/n]: "
        read -r
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            
            mkdir /quarantine/mysql_udfs

            # getting third column of mysql.func
            mysql -u root $password -sse "select * from mysql.func;" | awk '{print $3}' > /quarantine/mysql_udfs/udf_list.txt
            for udf in $(cat /quarantine/mysql_udfs/udf_list.txt); do

                #moving the function
                echo "quarantining $udf"
                mv $plugin_dir/$udf /quarantine/mysql_udfs/$udf
            done

            # restarting mysql
            service mariadb restart
            service mysql restart
        else
            echo "skipping UDF quarantine"
        fi
    fi
else
    echo "MySQL not installed"
fi


# kill php based webshells
if [[ -d "/var/www/html" ]]; then
    echo "## killing php based webshells" 
    find /etc -name php.ini -exec bash -c "echo 'disable_functions = proc_open, popen, disk_free_space, diskfreespace, leak, tmpfile, exec, system, shell_exec, passthru, show_source, system, phpinfo, pcntl_alarm, pcntl_fork, pcntl_waitpid, pcntl_wait, pcntl_wifexited, pcntl_wifstopped, pcntl_wifsignaled, pcntl_wexitstatus, pcntl_wtermsig, pcntl_wstopsig, pcntl_signal, pcntl_signal_dispatch, pcntl_get_last_error, pcntl_strerror, pcntl_sigprocmask, pcntl_sigwaitinfo, pcntl_sigtimedwait, pcntl_exec, pcntl_getpriority, pcntl_setpriority' >> {}" \;
    if command -v yum &> /dev/null; then
        service httpd restart
    else
        service apache2 restart
    fi
fi





# fix package manager
echo "## fixing package manager" 



# if the system is running ubuntu
if grep 'Ubuntu' /etc/*-release; then

    # backup old sources.list
    cp /etc/apt/sources.list /etc/apt/sources.list.bak

    # enumerate the major version of the distro
    majorver=$(lsb_release -r -s | awk -F. '{print $1}')

    # enumerate the codename of the distro
    codename=$(lsb_release -c -s)

    # If we are on 14.04 or newer, use current repos
    if [ $majorver -ge 14 ]; then 
        echo "
###### Ubuntu Main Repos
deb http://us.archive.ubuntu.com/ubuntu/ $codename main restricted universe multiverse
deb-src http://us.archive.ubuntu.com/ubuntu/ $codename main restricted universe multiverse

###### Ubuntu Update Repos
deb http://security.ubuntu.com/ubuntu/ $codename-security main restricted universe multiverse
deb http://us.archive.ubuntu.com/ubuntu/ $codename-updates main restricted universe multiverse
deb-src http://security.ubuntu.com/ubuntu/ $codename-security main restricted universe multiverse
deb-src http://us.archive.ubuntu.com/ubuntu/ $codename-updates main restricted universe multiverse
" > /etc/apt/sources.list

    # If we are running older than 14.04, use old-releases
    else 
        echo "
###### Ubuntu Main Repos
deb http://old-releases.ubuntu.com/ubuntu/ $codename main restricted universe multiverse
deb-src http://old-releases.ubuntu.com/ubuntu/ $codename main restricted universe multiverse

###### Ubuntu Update Repos
deb http://old-releases.ubuntu.com/ubuntu/ $codename-security main restricted universe multiverse
deb http://old-releases.ubuntu.com/ubuntu/ $codename-updates main restricted universe multiverse
deb-src http://old-releases.ubuntu.com/ubuntu/ $codename-security main restricted universe multiverse
deb-src http://old-releases.ubuntu.com/ubuntu/ $codename-updates main restricted universe multiverse
" > /etc/apt/sources.list
    fi

    # update the local repo database against the remote database
    apt-get update


    # make sure yum did not turn back on the firewall
    iptables -F
    iptables -X


    # reinstall certs to fix broken SSL/TLS
    apt-get install --reinstall apt-transport-https openssl ca-certificates -y

    # update the local repo database against the remote database
    apt-get update

# if the system is running fedora
elif grep 'Fedora' /etc/*-release; then

    # backup old repo files
    cp /etc/yum.repos.d/fedora.repo /etc/yum.repos.d/fedora.repo.bak

    # create a directory to backup old repo files to
    mkdir -p /etc/yum.repos.d.old/
    
    # move all current repo files into the backup folder
    mv /etc/yum.repos.d/* /etc/yum.repos.d.old/

    # configure yum repos to fedoraproject.org
    echo "
[fedora]
name=Fedora \$releasever - \$basearch
failovermethod=priority
baseurl=http://download.fedoraproject.org/pub/fedora/linux/releases/\$releasever/Everything/\$basearch/os/
metalink=https://mirrors.fedoraproject.org/metalink?repo=fedora-\$releasever&arch=\$basearch
enabled=1
metadata_expire=7d
gpgcheck=0
skip_if_unavailable=False

[updates]
name=Fedora \$releasever - \$basearch - Updates
failovermethod=priority
metalink=https://mirrors.fedoraproject.org/metalink?repo=updates-released-f\$releasever&arch=\$basearch
enabled=1
metadata_expire=6h
gpgcheck=0
skip_if_unavailable=False
    " > /etc/yum.repos.d/fedora.repo


    # make sure yum did not turn back on the firewall
    iptables -F
    iptables -X

    # update local yum cache
    yum makecache

    # ensure that the proper pki directory structure exists
    mkdir -p /etc/pki/{java/cacerts,tls/certs}
    touch /etc/pki/tls/certs/ca-bundle{.crt,.trust.crt}

    # reinstall certs to fix broken SSL/TLS
    yum reinstall openssl ca-certificates -y



# if the system is running oracle
elif grep 'Oracle' /etc/*-release; then

    # create a directory to backup old repo files to
    mkdir -p /etc/yum.repos.d.old/
    
    # move all current repo files into the backup folder
    mv /etc/yum.repos.d/* /etc/yum.repos.d.old/

    # configure yum repos to fedoraproject.org
    echo "
[ol9_baseos_latest]
name=Oracle Linux 9 BaseOS Latest (\$basearch)
baseurl=https://yum\$ociregion.\$ocidomain/repo/OracleLinux/OL9/baseos/latest/\$basearch/
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-oracle
gpgcheck=0
enabled=1

[ol9_appstream]
name=Oracle Linux 9 Application Stream Packages (\$basearch)
baseurl=https://yum\$ociregion.\$ocidomain/repo/OracleLinux/OL9/appstream/\$basearch/
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-oracle
gpgcheck=0
enabled=1

[ol9_UEKR7]
name=Oracle Linux 9 UEK Release 7 (\$basearch)
baseurl=https://yum\$ociregion.\$ocidomain/repo/OracleLinux/OL9/UEKR7/\$basearch/
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-oracle
gpgcheck=0
enabled=1
    " > /etc/yum.repos.d/oracle.repo
    
    # make sure yum did not turn back on the firewall
    iptables -F
    iptables -X

    # update local yum cache
    yum makecache

    # ensure that the proper pki directory structure exists
    mkdir -p /etc/pki/{java/cacerts,tls/certs}
    touch /etc/pki/tls/certs/ca-bundle{.crt,.trust.crt}

    # reinstall certs to fix broken SSL/TLS
    yum reinstall openssl ca-certificates -y

fi


echo "## setting up iptables" 

echo "- flushing iptables" 

# flush ipv4
iptables -P INPUT ACCEPT
iptables -P FORWARD ACCEPT
iptables -P OUTPUT ACCEPT
iptables -t nat -F
iptables -t mangle -F
iptables -F
iptables -X

# flush/drop ipv6
ip6tables -P INPUT DROP
ip6tables -P FORWARD DROP
ip6tables -P OUTPUT DROP
ip6tables -t nat -F
ip6tables -t mangle -F
ip6tables -F
ip6tables -X

# get flags
echo "- getting flags (if any)" 
t=
u=
while getopts 't:u:' i; do
    case $i in
        t)
            t=$OPTARG
            ;;
        u)
            u=$OPTARG
            ;;
    esac
done

# if no flags were passed, set default flags
if [ -z "$t" ] && [ -z "$u" ]; then
    t=80,443,53,110,8000,25
    u=53,123
fi

#if running over ssh, allow ssh
if [ "$IS_RUNNING_OVER_SSH" = true ]; then
    t=22,$t
fi


echo "-t $t"
echo "-u $u"

echo "- allowing loopback" 
iptables -A INPUT -i lo -j ACCEPT 
iptables -A OUTPUT -o lo -j ACCEPT 

echo "- allowing established and related connections" 
iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

echo "- allowing specified inbound ports" 

# let the for loop work on comma seporated lists
IFS=,

for port in $t; do
    iptables -A INPUT -p tcp --dport $port -j ACCEPT
done
for port in $u; do
    iptables -A INPUT -p udp --dport $port -j ACCEPT
done

echo "- allowing basic outbound ports" 
outTCP="80,443,53,22"
outUDP="53,123"
for port in $outTCP; do
    iptables -A OUTPUT -p tcp --dport $port -j ACCEPT
done
for port in $outUDP; do
    iptables -A OUTPUT -p udp --dport $port -j ACCEPT
done

iptables -L


echo "- setting default policy to drop" 
iptables -P INPUT DROP 
iptables -P OUTPUT DROP 
iptables -P FORWARD DROP 

echo "- flushing active connections" 
conntrack -F

echo "\`\`\`bash" 
iptables -L 
echo "\`\`\`" 


echo "- killing all bash, this will also kill this script." 
echo "- o7" 

} 2>&1 | tee "/quarantine/pocketLog-$(date '+%F-%H:%M:%S').md"
killall bash