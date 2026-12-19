lsync="$1"
rsync="$2"

ipAddress="192.168.x.x"
sshKeyFile="~/.ssh/id_rsa"
sshUser="user"
sshPort="port"

# set this to 1 to sync the local directory to the remote server
out=1

# set this to 1 to sync the remote directory to the local machine
in=1


# fileRegex is a grep -E regex to check which files to upload.
# Set this to * to upload everything
fileRegex="\.jpg|\.mkv|\.webp|\.pdf|\.jpeg|\.mp4|\.mp3|\.png|\.zip|\.webm"

# Likewise, fileIgnore is a grep -E regex for files to ignore.
fileIgnore="\.trashed|\.thumbnail"

runSshCmd() {
	ssh -n $sshUser@$ipAddress -i $sshKeyFile -p $sshPort "$*"
}

function progress(){
        printf "\r"
        echo -n "$1 out of $2 $3"
}

# get remote structure and make into unformatted state
echo "Gathering remote file structure"
ssh "$sshUser"@"$ipAddress" -i "$sshKeyFile" -p $sshPort "find \"${rsync}\" -type f" > .rSyncUnformatted

echo "Gathering the local file structure"
find "$lsync" -type f | grep -Ei "$fileRegex" > .lSyncUnformatted


echo "Formatting file lists"
# grep in the command removes empty lines and awk removes trailing white space
cat .lSyncUnformatted | sed "s/$(echo "$lsync" | sed 's/\//\\\//g')//g" | grep -Eiv "$fileIgnore" | grep -Ev '^$' | sort > .lSyncFormatted
cat .rSyncUnformatted | sed "s/$(echo "$rsync" | sed 's/\//\\\//g')//g" | grep -Eiv "$fileIgnore" | grep -Ev '^$' | sort > .rSyncFormatted

echo "Sorting"
[ $out -eq 1 ] && grep -v -F -x -f .rSyncFormatted .lSyncFormatted > .toUpload
[ $in -eq 1 ] && grep -v -F -x -f .lSyncFormatted .rSyncFormatted > .toDownload

# create the remote directories to be identical to the client device

echo "Creating remote directories"
remoteDir=""
rm .remoteDir 2> /dev/null
find "$lsync" -type d | sed "s/$(echo "$lsync" | sed 's/\//\\\//g')/$(echo "$rsync" | sed 's/\//\\\//g')/g" | while read l; do echo "\"$l\""; done | while read dir; do
	echo "mkdir -p $dir;" >> .remoteDir
done


echo "Creating local directories"
runSshCmd "find '$rsync' -type d" > .localDir
rsyncSed="$(echo $rsync | sed 's/\//\\\//g')"
lsyncSed="$(echo $lsync | sed 's/\//\\\//g')"



# make the local directory structure
[ $in -eq 1 ] && cat .localDir | sed "s/$rsyncSed//g" | while read x; do
	mkdir -p "$(echo "${lsync}${x}" | sed 's/\/\//\//g')" 2> /dev/null
done

# make the remote directory structure
# run commands in 200 lines at a time. This fails when there are thousands of folders
l=0
x=''
[ $out -eq 1 ] && for i in $(cat .remoteDir); do
	x=" ${x} ${i} "
	l=$((l+1))
	if [ $l -eq 200 ]; then
		runSshCmd "$x" 2> /dev/null
		l=0
		x=''
	fi
done

# Slopily do the last 200 (again), as the if statment above wont get these if there isnt a modulus of 200 folders
[ $out -eq 1 ] && runSshCmd "$(tail -n 200 .remoteDir)" 2> /dev/null

x=0
total="$(wc -l .toUpload | awk '{print $1}')"
[ $out -eq 1 ] && cat .toUpload | while read file; do
	remotepath="${rsync}${file}"
	localpath="${lsync}${file}"

	scp -P $sshPort -i $sshKeyFile "${localpath}" $sshUser@$ipAddress:"${remotepath}"
	((x++))
	progress $x $total "files uploaded"
done

total="$(wc -l .toDownload | awk '{print $1}')"
[ $in -eq 1 ] && cat .toDownload | while read file; do
	remotepath="$( echo ${rsync}${file} | sed 's/\/\//\//g')"
	localpath="$(  echo ${lsync}${file} | sed 's/\/\//\//g')"
	#echo "LPATH $localpath"
	#echo "RPATH $remotepath"
	scp -P $sshPort -i $sshKeyFile $sshUser@$ipAddress:"${remotepath}" "${localpath}" || rm "$localpath"
	((x++))
	progress $x $total "files downloaded"
done


# make sure the files are written
[ $out -eq 1 ] && runSshCmd "sync"
[ $in -eq 1 ] && sync
